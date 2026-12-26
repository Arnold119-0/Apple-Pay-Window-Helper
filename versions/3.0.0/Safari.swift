import AppKit
import ApplicationServices

// No AX application object is ever created for ChatGPT. The single-window
// screenshot service accepts only the panel explicitly pinned by the user.
struct FloatBox {
    let owner: pid_t
    let number: UInt32
    let frame: CGRect
}
final class DotLocator {
    private var pinned:(pid_t,UInt32,Date)?
    private(set) var label = "需定位 Dot"
    var hasPin: Bool { pinned != nil }
    init() {
        if let d = UserDefaults.standard.dictionary(forKey:"pinnedPanel"),
           let pid = d["owner"] as? Int, let wid = d["id"] as? Int, let date = d["launch"] as? Date,
           let p = pid_t(exactly:pid), let n = UInt32(exactly:wid),
           let app = NSRunningApplication(processIdentifier:p), app.bundleIdentifier == "com.openai.codex",
           app.launchDate == date {
            pinned = (p,n,date)
            _ = selected()
        }
    }
    func clearPin() {
        pinned = nil
        UserDefaults.standard.removeObject(forKey:"pinnedPanel")
        label = "需定位 Dot"
    }
    func visible() -> [FloatBox] {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier:"com.openai.codex")
        let ids = Set(apps.filter { !$0.isTerminated }.map(\.processIdentifier))
        guard !ids.isEmpty else { return [] }
        let data = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        return data.compactMap { v in
            guard let pid = v[kCGWindowOwnerPID as String] as? Int32, ids.contains(pid),
                  let n = v[kCGWindowNumber as String] as? UInt32,
                  let layer = v[kCGWindowLayer as String] as? Int, layer > 0,
                  layer < Int(CGWindowLevelForKey(.screenSaverWindow)),
                  (v[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let info = v[kCGWindowBounds as String] as? [String:Any],
                  let r = CGRect(dictionaryRepresentation:info as CFDictionary),
                  r.width >= 75, r.height >= 75 else { return nil }
            return FloatBox(owner:pid,number:n,frame:r)
        }
    }
    func pin() {
        clearPin()
        let cursor = NSEvent.mouseLocation
        let point = CGPoint(x:cursor.x,y:CGDisplayBounds(CGMainDisplayID()).height-cursor.y)
        let hits = visible().filter { $0.frame.contains(point) }
        guard hits.count == 1, let box = hits.first,
              let date = NSRunningApplication(processIdentifier:box.owner)?.launchDate else {
            label = "未定位，请再试一次"; return
        }
        pinned = (box.owner,box.number,date)
        UserDefaults.standard.set(["owner":Int(box.owner),"id":Int(box.number),"launch":date] as [String:Any],forKey:"pinnedPanel")
        label = "已定位 Dot"
    }
    func selected() -> FloatBox? {
        guard let (pid,number,launch) = pinned else { return nil }
        guard let app = NSRunningApplication(processIdentifier:pid), app.launchDate == launch,
              app.bundleIdentifier == "com.openai.codex", !app.isTerminated else {
            clearPin()
            return nil
        }
        guard let b = visible().first(where:{$0.owner == pid && $0.number == number}) else {
            label = "原窗口不可见，可重新定位"; return nil
        }
        label = "已定位 Dot"
        return b
    }
    func same(_ b:FloatBox) -> Bool {
        guard let cur = selected() else { return false }
        return cur.owner == b.owner && cur.number == b.number && nearly(cur.frame,b.frame,tolerance:1)
    }
}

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
    private let locator:DotLocator

    private init(_ app:NSRunningApplication, _ root:AXUIElement, _ w:AXUIElement, _ r:CGRect, _ screen:CGRect,_ locator:DotLocator) {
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
    private static func paymentSheet(_ s:AXUIElement) -> Bool {
        guard isSheet(s) else { return false }
        // Only read the container label/identifier; don't traverse the form.
        let children = value(s,kAXChildrenAttribute) as? [AXUIElement] ?? []
        for item in children.prefix(3) {
            let id = value(item,kAXIdentifierAttribute) as? String
            if id == "payment-sheet" { return true }
            let role = value(item,kAXRoleAttribute) as? String
            guard role != kAXButtonRole && role != kAXTextFieldRole && role != kAXStaticTextRole else { continue }
            for key in [kAXDescriptionAttribute,kAXTitleAttribute,kAXRoleDescriptionAttribute] {
                if (value(item,key) as? String) == "payment-sheet" { return true }
            }
        }
        return false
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
    private static func hosting(_ app:NSRunningApplication,_ root:AXUIElement,_ w:AXUIElement) -> Bool {
        // Called only after a PassKit start. Safari may have yielded focus to
        // the extension. A payment sheet can be remote and its AX tree may
        // contain no text at all; in that case check the attached sheet frame.
        if app.isActive || NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
            return true
        }
        let attached = sheets(w)
        if attached.contains(where:paymentSheet) { return true }
        func aligned(_ sheet:AXUIElement) -> Bool {
            guard let r = box(w), let s = box(sheet),
                  s.width >= 260, s.width <= 640, s.height >= 124, s.height <= 810,
                  abs(s.midX-r.midX) <= 18, s.minY >= r.minY-4, s.midY < r.maxY else { return false }
            return true
        }
        if let sheet = element(root,kAXFocusedWindowAttribute), isSheet(sheet) {
            if let host = hostOfSheet(sheet), !CFEqual(host,w) { return false }
            if paymentSheet(sheet) || aligned(sheet) { return true }
        }
        return attached.count == 1 && aligned(attached[0])
    }
    private static func reason(_ root:AXUIElement,_ w:AXUIElement) -> String {
        let focused = element(root,kAXFocusedWindowAttribute)
        let role = focused.map { isSheet($0) ? "表单" : (standard($0) ? "窗口" : "其他") } ?? "无"
        return "Safari 未在前台，未确认付款窗口。焦点为" + role + "，附属表单 " + String(sheets(w).count) + "。"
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
    static func prepare(automatic:Bool, locator:DotLocator) -> Route {
        guard AXIsProcessTrusted() else { return .skip("等待辅助功能授权") }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier:safariID)
            .first(where:{!$0.isTerminated && !$0.isHidden}) else { return .skip("请先打开 Safari 窗口") }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.3)
        guard let w = main(root), let r = box(w) else { return .wait("找不到 Safari 的普通主窗口。可尝试提前避让。") }
        AXUIElementSetMessagingTimeout(w,0.25)
        guard !automatic || hosting(app,root,w) else { return .wait(reason(root,w)) }
        guard (value(w,"AXFullScreen") as? Bool) == false,
              (value(w,kAXMinimizedAttribute) as? Bool) == false else {
            return .skip("请退出 Safari 全屏或最小化状态后再试。")
        }
        guard visible(r,app.processIdentifier) else { return .wait("当前桌面没有匹配的 Safari 窗口。") }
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
              !app.isHidden,Self.visible(r,pid),!dragging else { return false }
        return !automatic || Self.hosting(app,root,window)
    }
    func makePlan(_ overlay:FloatBox, outline:CGRect?, automatic:Bool) -> Choice {
        guard locator.same(overlay) else { return .skip("Dot 已移动，未调整。") }
        guard unchanged(automatic) else { return .skip("Safari 窗口已变化，本次跳过。") }
        guard let display=NSScreen.screens.first(where:{nearly(visibleBounds($0),validArea)}) else { return .skip("屏幕布局已变化。") }
        let goal:CGRect?
        let exclusion:CGRect
        if let outline {
            let scale = display.backingScaleFactor
            let gap = ceil(20/scale)
            exclusion = outline.insetBy(dx:-gap,dy:-gap)
            guard !outline.intersection(validArea).isEmpty, !exclusion.intersection(original).isEmpty else {
                return .skip("Dot 与 Safari 的间距已经足够。")
            }
            goal = Layout.preferred(original:original,dot:outline,visible:validArea,scale:scale)
        } else {
            exclusion = overlay.frame
            guard !original.intersection(exclusion).isEmpty else { return .skip("悬浮窗口与 Safari 没有重叠。") }
            goal = Layout.fit(original:original,dot:exclusion,visible:validArea)
        }
        guard let goal else {
            if let outline, outline.intersection(validArea).midY < validArea.midY {
                return .skip("顶边下移后空间不足，保留当前窗口。")
            }
            return .skip("没有足够空间，请把 Dot 放到桌面一侧。")
        }
        expectedOverlay = overlay
        return .use(Plan(window:self,original:original,desired:goal,dot:exclusion))
    }
    private func belongs() -> Bool {
        var id:pid_t = 0
        return !app.isTerminated && app.bundleIdentifier == safariID &&
            AXUIElementGetPid(window,&id) == .success && pid == id && AXIsProcessTrusted()
    }
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool {
        guard let b = expectedOverlay else { return false }
        return locator.same(b) && !dot.intersection(original).isEmpty
    }
    var stagedWrites: Bool { true }
    var dragging: Bool { NSEvent.pressedMouseButtons & 1 != 0 }
    func currentPaymentHost() -> Bool {
        guard belongs(), let main = Self.main(root) else { return false }
        return CFEqual(main,window) && Self.hosting(app,root,window)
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
