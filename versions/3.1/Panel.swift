import AppKit

final class Panel {
    private weak var app:App?
    private let window:NSWindow
    private let title=NSTextField(labelWithString:"")
    private let hint=NSTextField(wrappingLabelWithString:"")
    private let rows=(0..<6).map { _ in NSTextField(labelWithString:"") }
    private let icon=NSImageView()
    private let pin=NSButton(), access=NSButton(), preview=NSButton(), arm=NSButton(), restore=NSButton()
    private let pause=NSButton(), demo=NSButton()
    init(_ owner:App) {
        app=owner
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:524,height:490),
                        styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Apple Pay Window Helper 3.1"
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
        icon.frame=NSRect(x:24,y:430,width:36,height:36)
        icon.image=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:"Dot")
        icon.imageScaling = .scaleProportionallyUpOrDown
        parent.addSubview(icon)
        label(title,74,432,420,32,20,true)
        label(hint,25,374,474,48,13,false,.secondaryLabelColor)
        button(pin,"定位 Dot",#selector(App.pin),19,329,215)
        button(access,"允许辅助功能…",#selector(App.ask),240,329,265)
        line(317)
        for (i,t) in ["定位方式","Dot 位置","Safari 尺寸","付款遮挡","Dot 恢复","Safari 恢复"].enumerated() {
            let y=CGFloat(281-i*28)
            label(NSTextField(labelWithString:t),26,y,90,22,13,false,.secondaryLabelColor)
            label(rows[i],119,y,382,22,13,i>=4)
            rows[i].lineBreakMode = .byTruncatingTail
        }
        button(preview,"试运行 3 秒",#selector(App.preview),19,100,158)
        button(arm,"提前避让 60 秒",#selector(App.arm),180,100,164)
        button(restore,"立即恢复",#selector(App.reset),347,100,158)
        line(88)
        button(demo,"免扣费演示页",#selector(App.demo),19,42,163)
        button(pause,"暂停自动移位",#selector(App.toggle),183,42,175)
        button(NSButton(),"退出工具",#selector(App.quit),359,42,146)
        label(NSTextField(labelWithString:"仅调整已定位的 Dot 和 Safari 窗口。不会验证或提交付款。"),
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
        let matcher=app.panelControl.status
        let legacy=app.usable && !app.hasAnchor
        let source=legacy ? "沿用 3.0 参考图 · 本机识别" : matcher.label
        let searching = !app.busy && app.hasAnchor && (!app.usable || !app.trusted)
        let detail:String
        if app.locating { detail=app.pinMessage }
        else if searching { detail=source }
        else if !app.pinMessage.isEmpty { detail=app.pinMessage }
        else if j.generation==0 { detail=source }
        else { detail=j.sourceNote }
        let movement=searching ? "等待确认新窗口" : j.movement
        for (f,s) in zip(rows,[detail,movement,app.pair.safariStatus,j.occlusion,j.recovery,app.pair.safariRecovery]) {
            put(f,s); f.toolTip=s
        }
        pin.title = app.hasAnchor || app.hasLivePin ? "重新定位 Dot" : "定位 Dot"
        pin.isEnabled = !app.busy
        access.title=app.trusted ? "✓  辅助功能已开启" : "允许辅助功能…"
        access.isEnabled = !app.trusted && (!app.busy || app.pair.needsRetry)
        preview.title=j.phase == .retry ? "保留现位" : "试运行 3 秒"
        preview.isEnabled=app.ready || j.phase == .retry
        arm.isEnabled=app.ready
        restore.isEnabled=app.pair.busy
        restore.title = j.phase == .locating ? "取消移位" : "立即恢复"
        pause.title=app.pauseButton.title
        pause.isEnabled=app.pauseButton.isEnabled
        demo.isEnabled=app.ready
    }
}
