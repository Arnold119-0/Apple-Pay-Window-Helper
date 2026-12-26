import AppKit
import ApplicationServices

// No input synthesis, no inspection of chats or menu items. Only elevated
// windows of the installed desktop app are eligible. AX references are local.
struct FloatingFrame {
    let rect: CGRect
    let layer: Int
    let id: UInt32
    static func visible(_ pid: pid_t) -> [FloatingFrame] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        return all.compactMap { entry in
            guard entry[kCGWindowOwnerPID as String] as? Int32 == pid,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  layer > 0, layer < Int(CGWindowLevelForKey(.screenSaverWindow)),
                  let id = entry[kCGWindowNumber as String] as? UInt32,
                  let info = entry[kCGWindowBounds as String] as? [String:Any],
                  let rect = CGRect(dictionaryRepresentation:info as CFDictionary),
                  rect.width >= 75, rect.height >= 75,
                  (entry[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return FloatingFrame(rect:rect,layer:layer,id:id)
        }
    }
    static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX-b.minX) <= 3 && abs(a.minY-b.minY) <= 3 &&
        abs(a.width-b.width) <= 3 && abs(a.height-b.height) <= 3
    }
}

private func attribute(_ element: AXUIElement,_ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
    return result
}
private func writable(_ e: AXUIElement, _ name: String) -> Bool {
    var flag = DarwinBoolean(false)
    return AXUIElementIsAttributeSettable(e,name as CFString,&flag) == .success && flag.boolValue
}
private func frame(_ window: AXUIElement) -> CGRect? {
    var point = CGPoint.zero, size = CGSize.zero
    guard let p = attribute(window,kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
          let s = attribute(window,kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID(),
          AXValueGetValue(p as! AXValue,.cgPoint,&point),
          AXValueGetValue(s as! AXValue,.cgSize,&size) else { return nil }
    return CGRect(origin:point,size:size)
}
private func move(_ w: AXUIElement, to point: CGPoint) -> Bool {
    var p = point
    guard let value = AXValueCreate(.cgPoint,&p) else { return false }
    let r = AXUIElementSetAttributeValue(w,kAXPositionAttribute as CFString,value)
    return r == .success || r == .cannotComplete
}
private func minimize(_ w: AXUIElement, _ yes: Bool) -> Bool {
    let r = AXUIElementSetAttributeValue(w,kAXMinimizedAttribute as CFString,yes ? kCFBooleanTrue : kCFBooleanFalse)
    return r == .success || r == .cannotComplete
}

final class PetWindow: Host {
    let app: NSRunningApplication
    let window: AXUIElement
    let original: CGRect
    let id: UInt32
    var triedMinimize = false
    var parked = false
    var parkedPoint: CGPoint?
    var sentMinimize = false
    static var detail = ""
    static var chosen: (pid_t,UInt32)?
    static func target(_ app: NSRunningApplication?) -> PetWindow? {
        guard AXIsProcessTrusted() else { detail = "请先允许辅助功能"; return nil }
        guard let app, app.bundleIdentifier == "com.openai.codex", !app.isTerminated else {
            detail = "请先打开 ChatGPT"; return nil
        }
        let pid = app.processIdentifier
        let floats = FloatingFrame.visible(pid)
        guard !floats.isEmpty else { detail = "未找到置顶宠物窗口"; return nil }
        let target: FloatingFrame
        if let (owner,number) = chosen, owner == pid, let item = floats.first(where: { $0.id == number }) {
            target = item
        } else {
            detail = "请先在菜单中定位 Dot"
            return nil
        }
        let proc = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(proc,0.4)
        let windows = attribute(proc,kAXWindowsAttribute) as? [AXUIElement] ?? []
        let hits = windows.prefix(16).filter { window in
            AXUIElementSetMessagingTimeout(window,0.20)
            guard let f = frame(window), FloatingFrame.close(f,target.rect) else { return false }
            return (attribute(window,kAXMinimizedAttribute) as? Bool) != true &&
                (attribute(window,"AXFullScreen") as? Bool) != true &&
                (attribute(window,kAXRoleAttribute) as? String) == kAXWindowRole
        }
        guard hits.count == 1, let w = hits.first else {
            detail = "悬浮窗未提供唯一的辅助功能窗口"
            return nil
        }
        AXUIElementSetMessagingTimeout(w,0.35)
        guard writable(w,kAXMinimizedAttribute) || writable(w,kAXPositionAttribute) else {
            detail = "此悬浮窗不允许移动或最小化"; return nil
        }
        detail = "已识别置顶窗口"
        return PetWindow(app,w,target)
    }
    init(_ app: NSRunningApplication,_ w: AXUIElement,_ f: FloatingFrame) {
        self.app = app; window = w; original = f.rect; id = f.id
    }
    var isActive: Bool { app.isActive }
    var isTerminated: Bool { app.isTerminated }
    var minimized: Bool? { attribute(window,kAXMinimizedAttribute) as? Bool }
    var observation: DotState {
        guard AXIsProcessTrusted(), !isTerminated else { return .unknown }
        if sentMinimize {
            guard let state = minimized else { return .unknown }
            if state { return .minimized }
        }
        guard let current = frame(window) else { return .unknown }
        if FloatingFrame.close(current, original) {
            // Verify that the same elevated window is actually visible again.
            guard FloatingFrame.visible(app.processIdentifier).contains(where: {
                $0.id == id && FloatingFrame.close(original, $0.rect)
            }) else { return .unknown }
            return .original
        }
        guard parked, abs(current.minX-original.minX)>3 || abs(current.minY-original.minY)>3
        else { return .elsewhere }
        if let pin = parkedPoint {
            guard abs(pin.x-current.minX)<=3 && abs(pin.y-current.minY)<=3 else { return .elsewhere }
        } else {
            parkedPoint = current.origin
        }
        return .moved
    }
    var isHidden: Bool { observation != .original }
    func hide() -> Bool {
        guard !isTerminated, !isHidden, AXIsProcessTrusted(),
              FloatingFrame.visible(app.processIdentifier).contains(where: { $0.id == id && FloatingFrame.close(original,$0.rect) })
        else { return false }
        if !triedMinimize && minimized == false && writable(window,kAXMinimizedAttribute) {
            triedMinimize = true
            if minimize(window,true) {
                sentMinimize = true
                Self.detail = "已请求最小化悬浮窗"
                return true
            }
        }
        guard writable(window,kAXPositionAttribute) else { Self.detail = "无法移动悬浮窗"; return false }
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let displays = NSScreen.screens.map { screen in
            CGRect(x:screen.frame.minX,y:height-screen.frame.maxY,width:screen.frame.width,height:screen.frame.height)
        }
        guard let lowest = displays.max(by: { $0.maxY < $1.maxY }) else { return false }
        // Leave a small strip on the display. AppKit may clamp the result.
        let p = CGPoint(x:lowest.maxX-22, y:lowest.maxY-12)
        parkedPoint = nil
        parked = move(window,to:p)
        Self.detail = parked ? "已请求临时移至屏幕边缘" : "悬浮窗拒绝移动"
        return parked
    }
    func unhide() -> Bool {
        guard !app.isTerminated, AXIsProcessTrusted() else { return false }
        var ok = true
        if sentMinimize {
            guard let state = minimized else { return false }
            if state { ok = minimize(window,false) }
        }
        if parked {
            guard observation == .moved else { return false }
            ok = move(window,to:original.origin) && ok
        }
        return ok
    }
}
