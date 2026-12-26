import AppKit

final class Panel {
    private weak var app:App?
    private let window:NSWindow
    private let title=NSTextField(labelWithString:"")
    private let hint=NSTextField(wrappingLabelWithString:"")
    private let rows=(0..<4).map { _ in NSTextField(labelWithString:"") }
    private let icon=NSImageView()
    private let pin=NSButton(), access=NSButton(), preview=NSButton(), restore=NSButton()
    private let pause=NSButton(), demo=NSButton()
    init(_ owner:App) {
        app=owner
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:524,height:434),
                        styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Apple Pay Window Helper 3.0.1"
        window.isReleasedWhenClosed=false
        window.center()
        let parent=window.contentView!
        func line(_ y:CGFloat) {
            let s=NSBox(frame:NSRect(x:24,y:y,width:476,height:1));s.boxType = .separator;parent.addSubview(s)
        }
        func label(_ t:NSTextField,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,
                   _ size:CGFloat=13,_ bold:Bool=false,_ color:NSColor = .labelColor) {
            t.frame=NSRect(x:x,y:y,width:w,height:h)
            t.font = .systemFont(ofSize:size,weight:bold ? .semibold : .regular)
            t.textColor=color;parent.addSubview(t)
        }
        func button(_ b:NSButton,_ t:String,_ action:Selector,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat) {
            b.frame=NSRect(x:x,y:y,width:w,height:36)
            b.title=t;b.bezelStyle = .rounded;b.target=owner;b.action=action
            parent.addSubview(b)
        }
        icon.frame=NSRect(x:24,y:374,width:36,height:36)
        icon.image=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:"Dot")
        icon.imageScaling = .scaleProportionallyUpOrDown
        parent.addSubview(icon)
        label(title,74,376,420,32,20,true)
        label(hint,25,318,474,48,13,false,.secondaryLabelColor)
        button(pin,"定位 Dot",#selector(App.pin),19,273,215)
        button(access,"允许辅助功能…",#selector(App.ask),240,273,265)
        line(261)
        for (i,t) in ["定位方式","Dot 位置","付款遮挡","移回结果"].enumerated() {
            let y=CGFloat(225-i*28)
            label(NSTextField(labelWithString:t),26,y,90,22,13,false,.secondaryLabelColor)
            label(rows[i],119,y,382,22,13,i==3)
        }
        button(preview,"试运行 3 秒",#selector(App.preview),19,100,236)
        button(restore,"立即移回",#selector(App.reset),261,100,244)
        line(88)
        button(demo,"免扣费演示页",#selector(App.demo),19,42,163)
        button(pause,"暂停自动移位",#selector(App.toggle),183,42,175)
        button(NSButton(),"退出工具",#selector(App.quit),359,42,146)
        label(NSTextField(labelWithString:"只移动已定位的 Dot。不会点击、验证或提交付款。"),
              26,13,472,20,12,false,.secondaryLabelColor)
    }
    func showInBackground() { window.orderBack(nil) }
    func show() {
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    func render() {
        guard let app else { return }
        func put(_ f:NSTextField,_ str:String) { if f.stringValue != str { f.stringValue=str } }
        put(title,app.headline)
        put(hint,app.hint)
        icon.contentTintColor = app.ready ? .systemTeal : .secondaryLabelColor
        let j=app.journey
        let source=app.usable ? (app.hasAnchor ? "已定位 · 无需录屏" : "沿用 3.0 参考图 · 本机识别") : "请用鼠标定位 Dot"
        let detail=app.pinMessage.isEmpty ? (j.generation==0 ? source : j.sourceNote) : app.pinMessage
        for (f,s) in zip(rows,[detail,j.movement,j.occlusion,j.recovery]) {
            put(f,s); f.toolTip=s
        }
        pin.title = app.hasLivePin ? "重新定位 Dot" : "定位 Dot"
        pin.isEnabled = !app.busy
        access.title=app.trusted ? "✓  辅助功能已开启" : "允许辅助功能…"
        access.isEnabled = !app.trusted && (!app.busy || j.phase == .retry)
        preview.isEnabled=app.ready
        restore.isEnabled=j.busy
        restore.title = j.phase == .locating ? "取消移位" : "立即移回"
        pause.title=app.pauseButton.title
        pause.isEnabled=app.pauseButton.isEnabled
        demo.isEnabled=app.ready
    }
}
