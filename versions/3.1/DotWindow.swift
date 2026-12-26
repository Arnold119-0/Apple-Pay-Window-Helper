import AppKit
import ApplicationServices

private let dotOwner = "com.openai.codex"

private func appFor(_ key: PanelID) -> NSRunningApplication? {
    guard let app = NSRunningApplication(processIdentifier:key.owner), !app.isTerminated,
          app.bundleIdentifier == dotOwner, app.launchDate == key.launched else { return nil }
    return app
}


// Window metadata is used only to identify an explicitly selected panel.
// Never enumerate controls, web views, conversation text or payment fields.
private func rows(_ app: NSRunningApplication) -> [WindowRow] {
    guard app.bundleIdentifier == dotOwner, let launched=app.launchDate, !app.isTerminated,
          let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],
                                             kCGNullWindowID) as? [[String:Any]] else { return [] }
    return list.compactMap { entry in
        guard let pid=entry[kCGWindowOwnerPID as String] as? Int32, pid==app.processIdentifier,
              let n=entry[kCGWindowNumber as String] as? UInt32,
              let layer=entry[kCGWindowLayer as String] as? Int,
              (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let bounds=entry[kCGWindowBounds as String] as? [String:Any],
              let r=CGRect(dictionaryRepresentation:bounds as CFDictionary),
              r.width >= 75, r.height >= 75 else { return nil }
        return WindowRow(key:PanelID(owner:pid,number:n,launched:launched),frame:r,
                         layer:layer,elevated:layer>0 && layer<Int(CGWindowLevelForKey(.screenSaverWindow)))
    }
}

private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e,name as CFString,&value) == .success else { return nil }
    return value
}
// Some non-activating NSPanels omit an attribute. Distinguish that case
// from a timeout. Only an elevated, on-screen, independently identified
// panel can use this fallback, never the App's main or a minimized window.
private func flagIsClear(_ w:AXUIElement,_ name:String,root:AXUIElement) -> Bool {
    var result:CFTypeRef?
    switch AXUIElementCopyAttributeValue(w,name as CFString,&result) {
    case .success: return (result as? Bool)==false
    case .attributeUnsupported,.noValue:
        if name==kAXMainAttribute {
            guard let main=attribute(root,kAXMainWindowAttribute), CFGetTypeID(main)==AXUIElementGetTypeID() else { return false }
            return !CFEqual(main,w)
        }
        return name==kAXMinimizedAttribute || name=="AXFullScreen"
    default: return false
    }
}
private func geometry(_ w: AXUIElement) -> CGRect? {
    var point=CGPoint.zero, size=CGSize.zero
    guard let a=attribute(w,kAXPositionAttribute), CFGetTypeID(a)==AXValueGetTypeID(),
          let b=attribute(w,kAXSizeAttribute), CFGetTypeID(b)==AXValueGetTypeID(),
          AXValueGetValue(a as! AXValue,.cgPoint,&point),
          AXValueGetValue(b as! AXValue,.cgSize,&size),
          point.x.isFinite, point.y.isFinite, size.width>0, size.height>0 else { return nil }
    return CGRect(origin:point,size:size)
}

final class DotWindow: PanelControl {
    private var record:PinRecord?
    private var verified:PanelID?
    private var search=PanelSearch()
    var status:MatchStatus { search.status }
    var key:PanelID? { record?.id }
    var anchor:Anchor? { record?.anchor }
    var automaticallyFound:Bool { record?.automatic == true }
    private let queue=DispatchQueue(label:"io.github.Arnold119-0.WindowHelper.panel.lookup",qos:.userInitiated)
    private var bound: AXUIElement?
    private var boundKey: PanelID?
    var dragging: Bool { NSEvent.pressedMouseButtons & 1 != 0 }
    var screens: [CGRect] {
        let h = CGDisplayBounds(CGMainDisplayID()).height
        return NSScreen.screens.map {
            let r=$0.visibleFrame
            return CGRect(x:r.minX,y:h-r.maxY,width:r.width,height:r.height)
        }
    }

    init() {
        if let d=UserDefaults.standard.dictionary(forKey:"pinnedPanel") {
            record=PinRecord(saved:d)
            if anchor != nil { search.reset(.waiting) }
        }
    }

    private func save(_ pin:PinRecord, window:AXUIElement?) -> Bool {
        guard let data=pin.dictionary() else { return false }
        UserDefaults.standard.set(data,forKey:"pinnedPanel")
        record=pin
        bound=window
        boundKey=window == nil ? nil : pin.id
        verified=boundKey
        return true
    }
    private static func subrole(_ window: AXUIElement) -> String? {
        attribute(window,kAXSubroleAttribute) as? String
    }
    private func candidates(_ pin:PinRecord, original:Observation) -> MatchResult {
        let list=NSRunningApplication.runningApplications(withBundleIdentifier:dotOwner).flatMap(rows)
        return MatchResult.find(pin,in:list,screens:screens,original:original)
    }
    private func stillUnique(_ row:FloatBox) -> Bool {
        guard let pin=record, pin.id==row.key else { return false }
        if !pin.automatic { return true }
        guard case .unique(let found)=candidates(pin,original:.frame(row.frame)) else { return false }
        return found.key==row.key
    }
    func cancelSearch() {
        if status == .checking || status == .stabilizing { search.reset(.waiting) }
    }

    // During startup the prior ID is used only to protect a still-existing
    // panel. Discovery itself uses the calibration, not the old coordinates.
    // Callers must keep this disabled until BOTH window restorations finish.
    func refreshPin(now:Double,trusted:Bool,allowed:@escaping ()->Bool,
                    updated:@escaping (Bool)->Void) -> Bool {
        guard allowed(), let pin=record, let anchor=pin.anchor else {
            cancelSearch()
            return livePin
        }
        let original=observe(pin.id)
        if case .unavailable=original {
            search.reset(.hidden)
            verified=nil
            return false
        }
        if case .frame(let r)=original {
            guard anchor.footprint(in:r) != nil else {
                verified=nil
                search.reset(.incompatible)
                return false
            }
            if !pin.automatic && verified==pin.id && trusted { return true }
        } else {
            verified=nil
            bound=nil
            boundKey=nil
        }
        let result=candidates(pin,original:original)
        if case .unique(let w)=result {
            if verified==w.key && trusted { return true }
            if case .frame=original, let upgrade=pin.upgrading(from:w) {
                _=save(upgrade,window:nil)
            }
        }
        verified=nil
        if dragging { cancelSearch(); return false }
        guard let saved=record,
              let ticket=search.consider(result,record:saved,trusted:trusted,now:now) else { return false }
        let row=ticket.row
        queue.async { [weak self] in
            let hit=appFor(row.key).flatMap { Self.target($0,row.key,row.frame) }
            let role=hit.flatMap(Self.subrole)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.search.current(ticket) else { return }
                guard allowed(), !self.dragging, AXIsProcessTrusted(), let prior=self.record else {
                    self.cancelSearch()
                    return
                }
                let fresh=self.candidates(prior,original:self.observe(prior.id))
                let next=self.search.finish(ticket,record:prior,latest:fresh,
                    movable:hit != nil,subrole:role,now:ProcessInfo.processInfo.systemUptime)
                if let next, let hit, self.save(next,window:hit) {
                    updated(true)
                } else {
                    updated(false)
                }
            }
        }
        return false
    }

    var livePin: Bool {
        guard let id=key else { return false }
        if case .gone = observe(id) { return false }
        return true
    }
    func pin() -> Bool {
        let cursor=NSEvent.mouseLocation
        let point=CGPoint(x:cursor.x,y:CGDisplayBounds(CGMainDisplayID()).height-cursor.y)
        let hits=NSRunningApplication.runningApplications(withBundleIdentifier:dotOwner)
            .flatMap(rows).filter { $0.elevated && $0.frame.contains(point) }
        guard !dragging, hits.count==1, let row=hits.first,
              let value=Anchor(point:point,panel:row.frame), value.footprint(in:row.frame) != nil else { return false }
        let id=row.key
        var window:AXUIElement?
        if AXIsProcessTrusted() {
            guard let app=appFor(id), let candidate=Self.target(app,id,row.frame),
                  Self.unique(app,id,row.frame) else { return false }
            window=candidate
        }
        let pin=PinRecord(id:id,anchor:value,layer:row.layer,subrole:window.flatMap(Self.subrole),automatic:false)
        guard save(pin,window:window) else { return false }
        search.reset(.manual)
        return true
    }
    func observe(_ id:PanelID) -> Observation {
        guard id==key, let app=appFor(id) else { return .gone }
        guard let row=rows(app).first(where:{$0.key==id && $0.elevated}) else {
            if let one=CGWindowListCopyWindowInfo(.optionIncludingWindow,id.number) as? [[String:Any]],
               !one.contains(where:{ ($0[kCGWindowOwnerPID as String] as? Int32)==id.owner &&
                                      ($0[kCGWindowNumber as String] as? UInt32)==id.number }) {
                return .gone
            }
            return .unavailable
        }
        return .frame(row.frame)
    }
    func selected() -> FloatBox? {
        guard let id=key, case .frame(let f)=observe(id) else { return nil }
        return FloatBox(key:id,frame:f)
    }
    func same(_ box:FloatBox) -> Bool {
        guard case .frame(let current)=observe(box.key) else { return false }
        return nearly(box.frame,current,tolerance:1)
    }
    private static func unique(_ app:NSRunningApplication,_ id:PanelID,_ from:CGRect) -> Bool {
        let hits=rows(app).filter { nearly($0.frame,from,tolerance:2) }
        return hits.count == 1 && hits[0].key == id && hits[0].elevated
    }
    private static func target(_ app:NSRunningApplication, _ id:PanelID, _ from:CGRect) -> AXUIElement? {
        guard unique(app,id,from) else { return nil }
        let root=AXUIElementCreateApplication(id.owner)
        AXUIElementSetMessagingTimeout(root,0.30)
        guard let windows=attribute(root,kAXWindowsAttribute) as? [AXUIElement],
              windows.count<=48 else { return nil }
        let limit=ProcessInfo.processInfo.systemUptime+0.8
        var hits=[AXUIElement]()
        for candidate in windows {
            guard ProcessInfo.processInfo.systemUptime<limit else { return nil }
            AXUIElementSetMessagingTimeout(candidate,0.16)
            if let frame=geometry(candidate), nearly(frame,from,tolerance:2) { hits.append(candidate) }
        }
        var pid:pid_t = 0
        var settable=DarwinBoolean(false)
        guard hits.count==1, let window=hits.first,
              AXUIElementGetPid(window,&pid) == .success, pid==id.owner,
              (attribute(window,kAXRoleAttribute) as? String)==kAXWindowRole,
              flagIsClear(window,kAXMainAttribute,root:root),
              flagIsClear(window,kAXMinimizedAttribute,root:root),
              flagIsClear(window,"AXFullScreen",root:root),
              AXUIElementIsAttributeSettable(window,kAXPositionAttribute as CFString,&settable) == .success,
              settable.boolValue else { return nil }
        return window
    }

    // Do the potentially slow AX enumeration off the notification queue.
    // No writes here. A cancelled generation must never install a stale handle.
    func resolve(_ box:FloatBox, valid:@escaping ()->Bool, done:@escaping (Bool)->Void) {
        queue.async {
            let hit=appFor(box.key).flatMap { Self.target($0,box.key,box.frame) }
            DispatchQueue.main.async { [weak self] in
                guard let self, valid() else { return }
                guard let hit, self.same(box), self.stillUnique(box),
                  self.record?.subrole.map({ Self.subrole(hit)==$0 }) ?? true else { done(false);return }
                self.bound=hit; self.boundKey=box.key
                done(true)
            }
        }
    }

    func move(_ plan:MovePlan,from:CGRect,returning:Bool,correction:CGPoint) -> WriteResult {
        let id=plan.key
        guard AXIsProcessTrusted(), !dragging, id==key, let app=appFor(id),
              nearly(from,returning ? plan.parked : plan.home,tolerance:returning ? 3 : 1),
              (returning ? plan.allowsReturn(on:screens) : plan.plausible(on:screens)) else { return .refused }
        if !returning && !stillUnique(FloatBox(key:id,frame:from)) { return .refused }
        let w:AXUIElement
        if let bound, boundKey==id {
            w=bound
        } else if returning, let hit=Self.target(app,id,from) {
            w=hit
            bound=hit; boundKey=id
        } else { return .refused }
        guard let restore=plan.returnTarget(correction),
              returning || correction == .zero else { return .refused }
        var point=(returning ? restore : plan.corner).origin
        AXUIElementSetMessagingTimeout(w,0.065)
        guard let value=AXValueCreate(.cgPoint,&point),
              let current=geometry(w), nearly(current,from,tolerance:2), !dragging,
              appFor(id) != nil, Self.unique(app,id,from),
              (returning ? plan.allowsReturn(on:screens) : plan.plausible(on:screens)) else { return .refused }
        AXUIElementSetMessagingTimeout(w,0.35)
        switch AXUIElementSetAttributeValue(w,kAXPositionAttribute as CFString,value) {
        case .success: return .submitted
        case .cannotComplete: return .uncertain
        default: return .refused
        }
    }
}
