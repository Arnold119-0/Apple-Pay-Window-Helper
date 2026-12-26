import AppKit
import ApplicationServices

// Safari window access is restricted to ordinary windows and sheet metadata.
enum Route {
    case wait(String), skip(String), window(SafariTarget)
}

private let safariID = "com.apple.Safari"
private func value(_ e:AXUIElement, _ key:String) -> CFTypeRef? {
    var v:CFTypeRef?
    guard AXUIElementCopyAttributeValue(e,key as CFString,&v) == .success else { return nil }
    return v
}
private func element(_ e:AXUIElement, _ key:String) -> AXUIElement? {
    guard let v = value(e,key), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)
}
private func box(_ w:AXUIElement) -> CGRect? {
    var p = CGPoint.zero, s = CGSize.zero
    guard let a = value(w,kAXPositionAttribute), CFGetTypeID(a) == AXValueGetTypeID(),
          let b = value(w,kAXSizeAttribute), CFGetTypeID(b) == AXValueGetTypeID(),
          AXValueGetValue(a as! AXValue,.cgPoint,&p), AXValueGetValue(b as! AXValue,.cgSize,&s),
          p.x.isFinite,p.y.isFinite,s.width.isFinite,s.height.isFinite,
          s.width > 0, s.height > 0 else { return nil }
    return CGRect(origin:p,size:s)
}

private func visibleBounds(_ screen:NSScreen) -> CGRect {
    let f = screen.visibleFrame
    return CGRect(x:f.minX,y:CGDisplayBounds(CGMainDisplayID()).height-f.maxY,width:f.width,height:f.height)
}

final class SafariTarget: BrowserWindow {
    private let app: NSRunningApplication
    private let root: AXUIElement
    private let window: AXUIElement
    private let pid:pid_t
    private let validArea:CGRect
    let original:CGRect
    private var expectedOverlay:FloatBox?
    private let locator:DotWindow

    private init(_ app:NSRunningApplication, _ root:AXUIElement, _ w:AXUIElement, _ r:CGRect, _ screen:CGRect,_ locator:DotWindow) {
        self.locator=locator
        self.app=app; self.root=root; window=w; pid=app.processIdentifier; original=r; validArea=screen
    }
    private static func standard(_ w:AXUIElement) -> Bool {
        (value(w,kAXRoleAttribute) as? String) == kAXWindowRole &&
            (value(w,kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole
    }
    private static func isSheet(_ e:AXUIElement) -> Bool {
        (value(e,kAXRoleAttribute) as? String) == kAXSheetRole
    }
    private static func sheets(_ w:AXUIElement) -> [AXUIElement] {
        if let list = value(w,"AXSheets") as? [AXUIElement], !list.isEmpty { return list.filter(isSheet) }
        // Only look at immediate window children. Never walk into a web view.
        let children = value(w,kAXChildrenAttribute) as? [AXUIElement] ?? []
        return children.prefix(16).filter(isSheet)
    }
    private static func hostOfSheet(_ sheet:AXUIElement) -> AXUIElement? {
        guard isSheet(sheet) else { return nil }
        if let w = element(sheet,kAXWindowAttribute), standard(w) { return w }
        var e = sheet
        for _ in 0..<3 {
            guard let parent = element(e,kAXParentAttribute), !CFEqual(parent,e) else { break }
            if standard(parent) { return parent }
            if (value(parent,kAXRoleAttribute) as? String) == kAXApplicationRole { break }
            e = parent
        }
        return nil
    }
    // Safari can expose the PassKit sheet as a remote AX group. Match
    // identifiers and extension ownership without reading control values.
    private static func paymentSheet(_ sheet:AXUIElement) -> Bool {
        guard isSheet(sheet) else { return false }
        var queue=[(sheet,0)]
        var seen=0
        var header=false, dismiss=false, total=false
        let limit=ProcessInfo.processInfo.systemUptime+0.14
        while !queue.isEmpty, seen<28, ProcessInfo.processInfo.systemUptime<limit {
            let (item,depth)=queue.removeFirst()
            seen+=1
            var owner:pid_t=0
            if AXUIElementGetPid(item,&owner) == .success && owner>0 && owner != observedPID {
                if owner==passOwner { return true }
                if let app=NSRunningApplication(processIdentifier:owner),
                   app.bundleIdentifier == "com.apple.PassKit.PaymentAuthorizationUIExtension" ||
                    app.executableURL?.lastPathComponent == "com.apple.PassKit.PaymentAuthorizationUIExtension" {
                    return true
                }
            }
            let id=value(item,kAXIdentifierAttribute) as? String ?? ""
            if id == "payment-sheet" { return true }
            header = header || id=="header"
            dismiss = dismiss || id=="dismiss"
            total = total || id=="total"
            if header && dismiss && total { return true }
            guard depth<6,let role=value(item,kAXRoleAttribute) as? String,
                [kAXSheetRole,kAXGroupRole,kAXScrollAreaRole,"AXUnknown","AXRemoteUIElement","AXSplitGroup"].contains(role) else { continue }
            if role==kAXGroupRole {
                for key in [kAXDescriptionAttribute,kAXTitleAttribute,kAXRoleDescriptionAttribute] {
                    if (value(item,key) as? String)=="payment-sheet" { return true }
                }
            }
            let children=value(item,kAXChildrenAttribute) as? [AXUIElement] ?? []
            for child in children.prefix(8) where !CFEqual(child,item) { queue.append((child,depth+1)) }
        }
        return false
    }

    // A remote sheet may expose no identifiers at all. Remember only a
    // *new* focused Safari sheet and its precise parent during a PassKit
    // start. A pre-existing sheet or a merely centered dialog cannot match.
    private static var observer:AXObserver?
    private static var observedPID:pid_t=0
    private static var appearance:(sheet:AXUIElement, time:Double, front:Bool)?
    private static var passStarted = -Double.infinity
    private static var boundSheet:(sheet:AXUIElement,host:AXUIElement)?
    private static var passOwner:pid_t=0
    static func starting(_ now:Double,source:Int) {
        passOwner=pid_t(exactly:source) ?? 0
        passStarted=now
        boundSheet=nil
    }
    static func monitor(_ enabled:Bool) {
        let app=enabled ? NSRunningApplication.runningApplications(withBundleIdentifier:safariID)
            .first(where:{!$0.isTerminated}) : nil
        let current=app?.processIdentifier ?? 0
        if current==observedPID && (observer != nil || current==0) { return }
        if let old=observer { CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(old),.commonModes) }
        observer=nil;observedPID=current;appearance=nil;boundSheet=nil
        guard current>0 else { return }
        var candidate:AXObserver?
        let result=AXObserverCreate(current,{ _,item,notification,_ in
            guard notification as String == kAXSheetCreatedNotification else { return }
            let pid=SafariTarget.observedPID
            guard pid>0 else { return }
            let root=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(root,0.07)
            let created:AXUIElement
            if SafariTarget.isSheet(item) { created=item }
            else if SafariTarget.standard(item),
                    let focus=element(root,kAXFocusedWindowAttribute),SafariTarget.isSheet(focus),
                    SafariTarget.sheets(item).contains(where:{CFEqual($0,focus)}) {
                created=focus
            } else { return }
            let active=NSRunningApplication(processIdentifier:pid)?.isActive==true
            SafariTarget.appearance=(created,ProcessInfo.processInfo.systemUptime,active)
        },&candidate)
        guard result == .success,let candidate else { return }
        let root=AXUIElementCreateApplication(current)
        AXUIElementSetMessagingTimeout(root,0.08)
        _=AXObserverAddNotification(candidate,root,kAXSheetCreatedNotification as CFString,nil)
        observer=candidate
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(candidate),.commonModes)
    }

    private static func main(_ root:AXUIElement) -> AXUIElement? {
        let front = element(root,kAXFocusedWindowAttribute)
        if let front, isSheet(front) {
            if let host = hostOfSheet(front) { return host }
            let windows = value(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
            let matches = windows.prefix(16).filter {
                standard($0) && sheets($0).contains(where:{ CFEqual($0,front) })
            }
            if matches.count == 1 { return matches[0] }
        }
        if let w = element(root,kAXMainWindowAttribute) {
            if standard(w) { return w }
            if let host = hostOfSheet(w) { return host }
        }
        if let front, standard(front) { return front }
        let windows = value(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        let mains = windows.prefix(20).filter { (value($0,kAXMainAttribute) as? Bool) == true && standard($0) }
        if mains.count == 1 { return mains[0] }
        let owners = windows.prefix(20).filter { standard($0) && sheets($0).contains(where:paymentSheet) }
        return owners.count == 1 ? owners[0] : nil
    }
    private static func reason(_ root:AXUIElement,_ w:AXUIElement) -> String {
        let focused = element(root,kAXFocusedWindowAttribute)
        let role = focused.map { isSheet($0) ? "表单" : (standard($0) ? "窗口" : "其他") } ?? "无"
        return "未确认 Safari 付款窗口。焦点为" + role + "，附属表单 " + String(sheets(w).count) + "。"
    }
    private static func visible(_ r:CGRect, _ pid:pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        return list.contains { row in
            guard (row[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (row[kCGWindowLayer as String] as? Int) == 0,
                  let dict = row[kCGWindowBounds as String] as? [String:Any],
                  let frame = CGRect(dictionaryRepresentation:dict as CFDictionary) else { return false }
            return nearly(frame,r,tolerance:4)
        }
    }
    private static func identifiedSheet(_ root: AXUIElement,_ w:AXUIElement) -> Bool {
        let attached=sheets(w)
        if let focus=element(root,kAXFocusedWindowAttribute), isSheet(focus) {
            let host=hostOfSheet(focus)
            if let host,!CFEqual(host,w) { return false }
            let linked=host != nil || attached.contains(where:{CFEqual($0,focus)})
            if linked {
                if let existing=boundSheet,CFEqual(existing.sheet,focus),CFEqual(existing.host,w) { return true }
                let fresh = appearance.map { data in
                    data.front && CFEqual(data.sheet,focus) && abs(data.time-passStarted)<1.6 &&
                    attached.count==1 && CFEqual(attached[0],focus)
                } ?? false
                if fresh || paymentSheet(focus) {
                    boundSheet=(focus,w)
                    return true
                }
            }
        }
        guard attached.count==1, let sheet=attached.first else { return false }
        if let focus=element(root,kAXFocusedWindowAttribute), isSheet(focus), !CFEqual(focus,sheet) { return false }
        if let existing=boundSheet,CFEqual(existing.sheet,sheet),CFEqual(existing.host,w) { return true }
        if paymentSheet(sheet) { boundSheet=(sheet,w);return true }
        return false
    }
    static func prepare(automatic:Bool, locator:DotWindow) -> Route {
        guard AXIsProcessTrusted() else { return .skip("等待辅助功能授权") }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier:safariID)
            .first(where:{!$0.isTerminated && !$0.isHidden}) else { return .skip("请先打开 Safari 窗口") }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.12)
        guard let w = main(root), let r = box(w) else { return .wait("找不到 Safari 的普通主窗口。可尝试提前避让。") }
        AXUIElementSetMessagingTimeout(w,0.15)
        guard !automatic || identifiedSheet(root,w) else { return .wait(reason(root,w)) }
        guard (value(w,"AXFullScreen") as? Bool) == false,
              (value(w,kAXMinimizedAttribute) as? Bool) == false else {
            return .skip("请退出 Safari 全屏或最小化状态后再试。")
        }
        guard automatic || visible(r,app.processIdentifier) else { return .wait("当前桌面没有匹配的 Safari 窗口。") }
        let screens = NSScreen.screens.map(visibleBounds)
        guard let screen = screens.max(by: {
            let a = $0.intersection(r), b = $1.intersection(r)
            return a.width*a.height < b.width*b.height
        }), !screen.intersection(r).isEmpty, screen.insetBy(dx:-8,dy:-8).contains(CGPoint(x:r.minX,y:r.minY)) else {
            return .skip("Safari 跨屏或超出桌面，请先移到一个屏幕内。")
        }
        let wholeDisplay = NSScreen.screens.contains { display in
            guard nearly(visibleBounds(display),screen) else { return false }
            let f = display.frame
            let bounds = CGRect(x:f.minX,y:CGDisplayBounds(CGMainDisplayID()).height-f.maxY,width:f.width,height:f.height)
            return bounds.insetBy(dx:-8,dy:-8).contains(r)
        }
        guard wholeDisplay else {
            return .skip("窗口超出屏幕，请在 Safari 的“窗口”菜单中选“填充”。原窗口 \(dims(r))，桌面 \(dims(screen))。")
        }
        return .window(SafariTarget(app,root,w,r,screen,locator))
    }
    func unchanged(_ automatic:Bool) -> Bool {
        guard case .ready(let r) = read(),nearly(r,original),
              let main = Self.main(root), CFEqual(main,window),
              !app.isHidden, !dragging else { return false }
        return automatic ? Self.identifiedSheet(root,window) : Self.visible(r,pid)
    }
    func makePlan(_ corner: MovePlan, automatic:Bool) -> Choice {
        guard let overlay=locator.selected(), overlay.key==corner.key,
              sameSize(overlay.frame.size,corner.home.size),
              nearly(overlay.frame,corner.parked,tolerance:3)
        else { return .retryHost("等待 Dot 悬浮窗稳定") }
        guard nearly(validArea,corner.screen,tolerance:4) else { return .skip("Safari 和 Dot 在不同屏幕") }
        guard unchanged(automatic) else { return .retryHost("等待 Safari 付款窗口稳定") }
        guard let display=NSScreen.screens.first(where:{nearly(visibleBounds($0),validArea)}) else {
            return .skip("屏幕布局已变化")
        }
        guard let exclusion=SideLayout.exclusion(panel:overlay.frame,screen:validArea,scale:display.backingScaleFactor) else {
            return .skip("Dot 坐标不可用")
        }
        guard original.minX < exclusion.maxX else { return .skip("Safari 已留出足够的水平间距") }
        guard let desired=SideLayout.frame(original:original,screen:validArea,avoiding:exclusion) else {
            return .skip("可用宽度不足，保留 Safari 原位")
        }
        expectedOverlay=overlay
        return .use(Plan(window:self,original:original,desired:desired,dot:exclusion))
    }
    private func belongs() -> Bool {
        var id:pid_t = 0
        return !app.isTerminated && app.bundleIdentifier == safariID &&
            AXUIElementGetPid(window,&id) == .success && pid == id && AXIsProcessTrusted()
    }
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool {
        guard let b = expectedOverlay else { return false }
        guard let live=locator.selected(),live.key==b.key,
              sameSize(live.frame.size,b.frame.size), live.frame.maxX<=b.frame.maxX,
              abs(live.frame.minX-b.frame.minX)<=3,abs(live.frame.minY-b.frame.minY)<=64
        else { return false }
        return !dot.intersection(original).isEmpty
    }
    var stagedWrites: Bool { true }
    var dragging: Bool { NSEvent.pressedMouseButtons & 1 != 0 }
    func currentPaymentHost() -> Bool {
        guard belongs(), let main = Self.main(root) else { return false }
        return CFEqual(main,window) && Self.identifiedSheet(root,window)
    }
    func read() -> WindowState {
        if app.isTerminated { return .gone }
        guard belongs() else { return .unavailable }
        var role:CFTypeRef?
        let error = AXUIElementCopyAttributeValue(window,kAXRoleAttribute as CFString,&role)
        if error == .invalidUIElement { return .gone }
        guard error == .success, role as? String == kAXWindowRole,
              (value(window,"AXFullScreen") as? Bool) == false,
              (value(window,kAXMinimizedAttribute) as? Bool) == false,
              let rect = box(window) else { return .unavailable }
        return .ready(rect)
    }
    private func apply(_ key:String,_ val:AXValue) -> Bool {
        guard belongs(), Self.standard(window), case .ready = read(),
              NSScreen.screens.map(visibleBounds).contains(where:{ nearly($0,validArea,tolerance:4) })
        else { return false }
        let result = AXUIElementSetAttributeValue(window,key as CFString,val)
        return result == .success || result == .cannotComplete
    }
    func setOrigin(_ point:CGPoint) -> Bool {
        guard validArea.insetBy(dx:-8,dy:-8).contains(point) else { return false }
        var pt=point
        guard let val=AXValueCreate(.cgPoint,&pt) else { return false }
        return apply(kAXPositionAttribute,val)
    }
    func setSize(_ size:CGSize) -> Bool {
        guard size.width<=original.width+2,size.height<=original.height+2,
              size.width>=530,size.height>=420 else { return false }
        var s=size
        guard let val=AXValueCreate(.cgSize,&s) else { return false }
        return apply(kAXSizeAttribute,val)
    }
}
