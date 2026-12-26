import AppKit

/// A normal window, reachable via Finder or the Dock even if macOS clips the status item.
final class Controls: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let statusLine = NSTextField(labelWithString:"")
    private let instructions = NSTextField(wrappingLabelWithString:"")
    private let evidence = NSTextField(wrappingLabelWithString:"")
    private let feedback = NSTextField(wrappingLabelWithString:"")
    private let permission = NSButton()
    private let locate = NSButton()
    private let preview = NSButton()
    private let pause = NSButton()
    private let restore = NSButton()
    private let demo = NSButton()
    private weak var controller: Controller?

    init(_ controller: Controller) {
        self.controller = controller
        let win = NSWindow(contentRect:NSRect(x:0,y:0,width:516,height:422),
                           styleMask:[.titled,.closable,.miniaturizable],
                           backing:.buffered,defer:false)
        window = win
        super.init()
        win.title = "Apple Pay Window Helper 1.2.1"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        guard let content = win.contentView else { return }
        func label(_ text: NSTextField, _ rect: NSRect, size: CGFloat,
                   weight: NSFont.Weight = .regular, color: NSColor = .labelColor) {
            text.frame = rect
            text.font = .systemFont(ofSize:size,weight:weight)
            text.textColor = color
            content.addSubview(text)
        }
        func button(_ b: NSButton, _ text: String, _ action: Selector, _ x: CGFloat,
                    _ y: CGFloat, _ width: CGFloat) {
            b.frame = NSRect(x:x,y:y,width:width,height:35)
            b.bezelStyle = .rounded
            b.title = text
            b.target = controller
            b.action = action
            content.addSubview(b)
        }
        func line(_ y:CGFloat) {
            let l = NSBox(frame:NSRect(x:24,y:y,width:468,height:1))
            l.boxType = .separator
            content.addSubview(l)
        }
        let badge = NSImageView(frame:NSRect(x:25,y:363,width:36,height:36))
        badge.image = NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:nil)
        badge.imageScaling = .scaleProportionallyUpOrDown
        badge.contentTintColor = .systemTeal
        content.addSubview(badge)
        label(statusLine, NSRect(x:74,y:365,width:420,height:30), size:20,weight:.semibold)
        label(instructions, NSRect(x:26,y:299,width:464,height:57), size:13,color:.secondaryLabelColor)
        button(permission,"允许辅助功能…",#selector(Controller.ask),20,257,151)
        button(locate,"定位 Dot",#selector(Controller.locate),20,257,151)
        button(preview,"试一下隐藏与恢复（3 秒）",#selector(Controller.tryIt),174,257,208)
        button(restore,"立即恢复",#selector(Controller.restore),385,257,111)
        line(244)
        label(NSTextField(labelWithString:"本次检测"),NSRect(x:26,y:207,width:162,height:23),size:15,weight:.semibold)
        label(evidence,NSRect(x:26,y:135,width:464,height:68),size:13)
        label(feedback,NSRect(x:26,y:94,width:464,height:39),size:12,color:.secondaryLabelColor)
        line(87)
        button(demo,"Apple Pay 免扣费测试…",#selector(Controller.demo),20,42,190)
        button(pause,"暂停自动避让",#selector(Controller.toggleWatch),212,42,147)
        button(NSButton(),"退出工具",#selector(Controller.quit),365,42,131)
        let hint = NSTextField(labelWithString:"关窗后继续运行。双击“应用程序”中的 Apple Pay Window Helper 可再次打开。")
        label(hint, NSRect(x:26,y:16,width:468,height:18),size:11,color:.secondaryLabelColor)
    }
    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func update() {
        guard let c = controller else { return }
        func set(_ field:NSTextField, _ value:String) {
            if field.stringValue != value { field.stringValue = value }
        }
        let needsSelection = PetWindow.chosen == nil
        let title = c.trusted && needsSelection && !c.locating && !c.paused && !c.streamFailed ? "请先定位 Dot" : c.status.title
        set(statusLine,title)
        if !c.trusted {
            set(instructions,"本工具只尝试最小化和还原指定的 ChatGPT 悬浮窗。权限可控制其他应用。请自行在系统设置中只允许 Apple Pay Window Helper。")
        } else if c.locating {
            set(instructions,"现在把鼠标停在桌面的 Dot 身上，无需点击。倒计时结束时只读取一次指针位置。")
        } else if c.paused && needsSelection {
            set(instructions,"默认暂停。点“定位 Dot”，把鼠标停在宠物身上 3 秒。仅支持可最小化的悬浮窗，不会改变位置。")
        } else if c.paused {
            set(instructions,"已定位。点“继续自动避让”后可以试运行。只尝试最小化与还原，不会改变位置。")
        } else if needsSelection {
            set(instructions,"保持 Dot 可见。点击“定位 Dot”后，马上把鼠标停在宠物身上 3 秒，不用点击。只会操作你指认的那一个悬浮窗。")
        } else {
            set(instructions,"先试运行 3 秒，再到 Safari 的免扣费演示页打开 Apple Pay。看到触控 ID 后点取消即可，无需验证指纹。")
        }
        permission.isHidden = c.trusted
        locate.isHidden = !c.trusted
        locate.isEnabled = c.selectPet.isEnabled
        preview.isEnabled = c.preview.isEnabled
        pause.title = c.toggle.title
        pause.isEnabled = c.toggle.isEnabled && !c.locating
        demo.isEnabled = c.preview.isEnabled
        restore.isEnabled = c.reset.isEnabled
        set(evidence,c.engine.evidence)
        set(feedback,[c.note.title,c.detail.title].filter{!$0.isEmpty}.joined(separator:"\n"))
    }
}
