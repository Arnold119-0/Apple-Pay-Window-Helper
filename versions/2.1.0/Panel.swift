import AppKit

final class Panel {
    private weak var owner:App?
    let window:NSWindow
    private let title=NSTextField(labelWithString:"")
    private let hint=NSTextField(wrappingLabelWithString:"")
    private let result=NSTextField(wrappingLabelWithString:"")
    private let rows=(0..<4).map { _ in NSTextField(labelWithString:"") }
    private let icon=NSImageView()
    private let allow=NSButton(), preview=NSButton(), pre=NSButton(), restore=NSButton()
    private let pause=NSButton(), pin=NSButton(), demo=NSButton()
    init(_ controller:App) {
        owner=controller
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:540,height:447),
                          styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Apple Pay Window Helper  ·  Safari"
        window.isReleasedWhenClosed=false
        window.center()
        let content=window.contentView!
        func line(_ y:CGFloat) {
            let v=NSBox(frame:NSRect(x:24,y:y,width:492,height:1));v.boxType = .separator;content.addSubview(v)
        }
        func label(_ t:NSTextField,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,
                   _ size:CGFloat=13,_ bold:Bool=false,_ color:NSColor = .labelColor) {
            t.frame=NSRect(x:x,y:y,width:w,height:h)
            t.font = .systemFont(ofSize:size,weight:bold ? .semibold : .regular)
            t.textColor=color;content.addSubview(t)
        }
        func button(_ b:NSButton,_ t:String,_ action:Selector,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) {
            b.frame=NSRect(x:x,y:y,width:w,height:36)
            b.title=t;b.bezelStyle = .rounded;b.target=controller;b.action=action
            content.addSubview(b)
        }
        icon.frame=NSRect(x:26,y:386,width:38,height:38)
        icon.image = NSImage(systemSymbolName:"macwindow",accessibilityDescription:"Safari")
        icon.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(icon)
        label(title,78,388,440,29,20,true)
        label(hint,27,324,490,54,13,false,.secondaryLabelColor)
        button(allow,"允许辅助功能…",#selector(App.ask),21,284,171)
        button(preview,"试运行 3 秒",#selector(App.preview),21,284,171)
        button(pre,"提前避让（60 秒）",#selector(App.arm),193,284,176)
        button(restore,"立即恢复",#selector(App.reset),371,284,148)
        line(273)
        for (i,name) in ["Dot 位置","Safari 窗口","付款遮挡","恢复结果"].enumerated() {
            let y=CGFloat(237-i*27)
            label(NSTextField(labelWithString:name),27,y,100,21,13,false,.secondaryLabelColor)
            label(rows[i],135,y,378,21,13,i==3)
        }
        label(result,27,106,488,42,13,false,.secondaryLabelColor)
        line(100)
        button(pin,"定位 Dot",#selector(App.pin),20,55,110)
        button(demo,"免扣费演示页",#selector(App.demo),131,55,132)
        button(pause,"暂停自动避让",#selector(App.toggle),264,55,145)
        button(NSButton(),"退出工具",#selector(App.quit),410,55,110)
        label(NSTextField(labelWithString:"关闭此窗口后仍会运行。点程序坞图标可以重新打开。"),27,18,490,22,12,false,.secondaryLabelColor)
    }
    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    func render() {
        guard let c=owner else { return }
        func put(_ f:NSTextField,_ str:String) { if f.stringValue != str { f.stringValue=str } }
        put(title,c.headline)
        icon.contentTintColor = c.trusted && !c.paused ? .systemTeal : .secondaryLabelColor
        let help:String
        if !c.trusted { help="请在“隐私与安全性 → 辅助功能”中允许新版 Apple Pay Window Helper。该权限可控制其他应用，本工具只调整 Safari 的普通窗口。" }
        else if c.locating { help="把鼠标停在 Dot 身上 3 秒，无需点击。只会读取一次鼠标位置，不会移动宠物。" }
        else if c.session.mode == .armed { help="请在倒计时内回到 Safari 打开 Apple Pay。如果没有打开，到时会自动恢复。" }
        else if c.session.mode == .retry { help="请将 Safari 原窗口移回原屏幕、退出全屏或取消最小化，然后重试恢复。" }
        else { help="Apple Pay 弹出时，Safari 会给 Dot 留出空间。付款完成或取消后自动还原。手动改过的布局会保留。若识别有误，请点“定位 Dot”。" }
        put(hint,help);put(result,c.session.note)
        for (f,s) in zip(rows,[c.locator.label,c.session.action,c.session.occlusion,c.session.restore]) { put(f,s) }
        allow.isHidden=c.trusted;preview.isHidden = !c.trusted
        pre.isEnabled=c.ready;preview.isEnabled=c.ready;restore.isEnabled=c.session.needsRestore
        pin.isEnabled=c.locate.isEnabled;pause.isEnabled=c.pause.isEnabled
        pause.title=c.pause.title;demo.isEnabled = !c.session.busy && !c.locating
    }
}
