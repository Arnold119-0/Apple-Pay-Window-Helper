import AppKit
import ApplicationServices

// The only interaction with Dot is reading the geometry of visible elevated
// windows. No AX application object is ever created for ChatGPT.
struct FloatBox {
    let owner: pid_t
    let number: UInt32
    let frame: CGRect
}
final class DotLocator {
    private var pinFailed = false
    private var pinned:(pid_t,UInt32)?
    private(set) var label = "自动识别唯一的悬浮窗"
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
        pinFailed=true; pinned=nil
        let cursor = NSEvent.mouseLocation
        let point = CGPoint(x:cursor.x,y:CGDisplayBounds(CGMainDisplayID()).height-cursor.y)
        let hits = visible().filter { $0.frame.contains(point) }
        guard hits.count == 1, let box = hits.first else {
            label = "未定位，鼠标下需要有且只有一个悬浮窗"; return
        }
        pinFailed=false
        pinned = (box.owner,box.number)
        label = "已定位 Dot · \(dims(box.frame))"
    }
    func lookup() -> CGRect? {
        guard !pinFailed else { return nil }
        let boxes = visible()
        if let (pid,number) = pinned {
            guard let b = boxes.first(where:{$0.owner == pid && $0.number == number}) else {
                label = "原悬浮窗已消失，请重新定位 Dot"; return nil
            }
            label = "已定位 Dot · \(dims(b.frame))"
            return b.frame
        }
        guard boxes.count == 1, let b = boxes.first else {
            label = boxes.isEmpty ? "未找到可见的 Dot" : "有多个悬浮窗，请先定位 Dot"
            return nil
        }
        label = "自动识别 · \(dims(b.frame))"
        return b.frame
    }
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
    private let original:CGRect
    private let locator:DotLocator

    private init(_ app:NSRunningApplication, _ root:AXUIElement, _ w:AXUIElement, _ r:CGRect, _ screen:CGRect,_ locator:DotLocator) {
        self.locator=locator
        self.app=app; self.root=root; window=w; pid=app.processIdentifier; original=r; validArea=screen
    }
    private static func standard(_ w:AXUIElement) -> Bool {
        (value(w,kAXRoleAttribute) as? String) == kAXWindowRole &&
            (value(w,kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole
    }
    private static func main(_ root:AXUIElement) -> AXUIElement? {
        // The focused element can be an attached payment sheet, which is
        // never resized. Only Safari's regular document window is eligible.
        if let w = element(root,kAXMainWindowAttribute), standard(w) { return w }
        if let w = element(root,kAXFocusedWindowAttribute), standard(w) { return w }
        let windows = value(root,kAXWindowsAttribute) as? [AXUIElement] ?? []
        let mains = windows.prefix(20).filter { (value($0,kAXMainAttribute) as? Bool) == true && standard($0) }
        return mains.count == 1 ? mains[0] : nil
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
    static func choose(automatic:Bool, locator:DotLocator) -> Choice {
        guard AXIsProcessTrusted() else { return .skip("等待辅助功能授权") }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier:safariID)
            .first(where:{!$0.isTerminated && !$0.isHidden}) else { return .skip("请先打开 Safari 窗口") }
        guard !automatic || app.isActive else { return .skip("Safari 未在前台，未调整") }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.3)
        guard let w = main(root), let r = box(w) else { return .skip("找不到 Safari 的普通主窗口。可尝试提前避让。") }
        AXUIElementSetMessagingTimeout(w,0.25)
        guard (value(w,"AXFullScreen") as? Bool) == false,
              (value(w,kAXMinimizedAttribute) as? Bool) == false else {
            return .skip("请退出 Safari 全屏或最小化状态后再试。")
        }
        guard visible(r,app.processIdentifier) else { return .skip("当前桌面没有匹配的 Safari 窗口。") }
        guard let dot = locator.lookup() else { return .skip(locator.label) }
        guard !r.intersection(dot).isEmpty else { return .skip("Safari 和 Dot 没有重叠，无需调整。") }
        let screens = NSScreen.screens.map(visibleBounds)
        guard let screen = screens.max(by: {
            let a = $0.intersection(r), b = $1.intersection(r)
            return a.width*a.height < b.width*b.height
        }), !screen.intersection(r).isEmpty, screen.insetBy(dx:-8,dy:-8).contains(CGPoint(x:r.minX,y:r.minY)) else {
            return .skip("Safari 跨屏或超出桌面，请先移到一个屏幕内。")
        }
        guard let goal = Layout.fit(original:r,dot:dot,visible:screen) else {
            return .skip("没有足够空间，请把 Dot 放在桌面一侧。")
        }
        let wholeDisplay = NSScreen.screens.contains { display in
            guard nearly(visibleBounds(display),screen) else { return false }
            let f = display.frame
            let bounds = CGRect(x:f.minX,y:CGDisplayBounds(CGMainDisplayID()).height-f.maxY,width:f.width,height:f.height)
            return bounds.insetBy(dx:-8,dy:-8).contains(r)
        }
        guard wholeDisplay else { return .skip("Safari 跨越了显示器，未调整。") }
        let host = SafariTarget(app,root,w,r,screen,locator)
        return .use(Plan(window:host,original:r,desired:goal,dot:dot))
    }
    private func belongs() -> Bool {
        var id:pid_t = 0
        return !app.isTerminated && app.bundleIdentifier == safariID &&
            AXUIElementGetPid(window,&id) == .success && pid == id && AXIsProcessTrusted()
    }
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool {
        guard let current = locator.lookup() else { return false }
        return nearly(current,dot,tolerance:4) && !current.intersection(original).isEmpty
    }
    func currentPaymentHost() -> Bool {
        guard belongs(),app.isActive,let main = Self.main(root) else { return false }
        return CFEqual(main,window)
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
