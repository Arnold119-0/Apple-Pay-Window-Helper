import AppKit

final class Panel {
    private weak var owner:App?
    let window:NSWindow
    private let title=NSTextField(labelWithString:"")
    private let hint=NSTextField(wrappingLabelWithString:"")
    private let result=NSTextField(wrappingLabelWithString:"")
    private let rows=(0..<4).map { _ in NSTextField(labelWithString:"") }
    private let icon=NSImageView(), pic=NSImageView()
    private let upload=NSButton(), forget=NSButton(), screen=NSButton()
    private let allow=NSButton(), preview=NSButton(), pre=NSButton(), restore=NSButton()
    private let pause=NSButton(), pin=NSButton(), demo=NSButton(), compat=NSButton()
    private var lastImage:CGImage?
    init(_ controller:App) {
        owner=controller
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:563),
                         styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Apple Pay Window Helper   ·   Safari"
        window.isReleasedWhenClosed=false
        window.center()
        let content=window.contentView!
        func line(_ y:CGFloat) {
            let v=NSBox(frame:NSRect(x:24,y:y,width:532,height:1));v.boxType = .separator;content.addSubview(v)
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
        icon.frame=NSRect(x:25,y:504,width:36,height:36)
        icon.image = NSImage(systemSymbolName:"viewfinder",accessibilityDescription:"本机轮廓识别")
        icon.imageScaling = .scaleProportionallyUpOrDown
        content.addSubview(icon)
        label(title,72,507,480,30,20,true)
        label(hint,26,448,532,50,13,false,.secondaryLabelColor)
        pic.frame=NSRect(x:27,y:351,width:78,height:78)
        pic.imageScaling = .scaleProportionallyUpOrDown
        pic.wantsLayer=true
        pic.layer?.cornerRadius=12
        pic.layer?.backgroundColor=NSColor.systemGray.withAlphaComponent(0.12).cgColor
        content.addSubview(pic)
        button(upload,"选择参考图…",#selector(App.chooseFile),119,396,148)
        button(pin,"定位 Dot",#selector(App.pin),270,396,143)
        button(forget,"移除参考图",#selector(App.forget),417,396,142)
        button(allow,"允许辅助功能…",#selector(App.ask),119,353,210)
        button(screen,"允许录屏…",#selector(App.askScreen),336,353,223)
        compat.frame=NSRect(x:26,y:313,width:530,height:28)
        compat.setButtonType(.switch)
        compat.title="轮廓匹配失败时，允许按整个悬浮窗避让（2.3 模式）"
        compat.target=controller;compat.action = #selector(App.fallback)
        content.addSubview(compat)
        line(304)
        button(preview,"试运行 3 秒",#selector(App.preview),20,257,166)
        button(pre,"提前避让（兼容模式）",#selector(App.arm),190,257,208)
        button(restore,"立即恢复",#selector(App.reset),402,257,157)
        for (i,name) in ["轮廓识别","Safari 窗口","付款遮挡","恢复结果"].enumerated() {
            let y=CGFloat(225-i*25)
            label(NSTextField(labelWithString:name),27,y,100,21,13,false,.secondaryLabelColor)
            label(rows[i],127,y,430,21,13,i==3)
        }
        label(result,27,101,529,43,13,false,.secondaryLabelColor)
        line(94)
        button(demo,"免扣费演示页",#selector(App.demo),20,50,164)
        button(pause,"暂停自动避让",#selector(App.toggle),190,50,208)
        button(NSButton(),"退出工具",#selector(App.quit),402,50,157)
        label(NSTextField(labelWithString:"仅在本机处理，不保存实时画面。关闭此窗口后仍会运行。"),27,15,530,22,12,false,.secondaryLabelColor)
    }
    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)
    }
    func render() {
        guard let c=owner else { return }
        func put(_ f:NSTextField,_ str:String) { if f.stringValue != str { f.stringValue=str } }
        put(title,c.headline);put(hint,c.hint)
        icon.contentTintColor = c.ready ? .systemTeal : .secondaryLabelColor
        if lastImage !== c.reference?.thumbnail || pic.image == nil {
            lastImage=c.reference?.thumbnail
            if let t=lastImage { pic.image=NSImage(cgImage:t,size:.zero) }
            else { pic.image=NSImage(systemSymbolName:"pawprint",accessibilityDescription:"待选择参考图") }
        }
        put(result,c.session.note)
        for (f,s) in zip(rows,[c.info,c.session.action,c.session.occlusion,c.session.restore]) {
            put(f,s); f.toolTip=s
        }
        upload.title = c.reference == nil ? "选择参考图…" : "更换参考图…"
        upload.isEnabled = !c.busy; forget.isEnabled = !c.busy && c.reference != nil
        allow.title=c.trusted ? "✓  辅助功能已开启" : "允许辅助功能…"
        screen.title=c.screenAllowed ? "✓  录屏权限已开启" : "允许录屏…"
        allow.isEnabled = !c.trusted && !c.busy && c.reference != nil
        screen.isEnabled = !c.screenAllowed && !c.busy && c.reference != nil
        pin.title = c.locator.hasPin ? "重新定位 Dot" : "定位 Dot"
        pin.toolTip=c.locator.label
        compat.state=c.useFallback ? .on : .off
        compat.isEnabled = !c.busy
        pre.isEnabled=c.ready;preview.isEnabled=c.ready;restore.isEnabled=c.session.needsRestore
        pin.isEnabled=c.locate.isEnabled;pause.isEnabled=c.pause.isEnabled
        pause.title=c.pause.title;demo.isEnabled = c.ready
    }
}
