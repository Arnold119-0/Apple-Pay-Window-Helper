import AppKit

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var now: Double { ProcessInfo.processInfo.systemUptime }
    let locator = DotLocator()
    lazy var session = Session { [weak self] automatic in
        guard let self else { return .skip("未启动") }
        return SafariTarget.choose(automatic:automatic,locator:self.locator)
    }
    var trusted = false
    var paused = false
    var locating = false
    var quitting = false
    var sleeping = false
    var error = false
    var panel: Panel?
    var stream: Stream?
    var timer: Timer?
    var watcher: Timer?
    let menu = NSMenu()
    var item:NSStatusItem!
    let status = NSMenuItem(), prepare = NSMenuItem(), tryButton = NSMenuItem()
    let pause = NSMenuItem(), restore = NSMenuItem(), locate = NSMenuItem()
    var oldSymbol = ""
    var ready:Bool { trusted && !paused && !locating && stream != nil && !error && !session.busy }
    var headline:String {
        if session.mode == .retry { return "等待恢复 Safari" }
        if !trusted { return "需要辅助功能权限" }
        if locating { return "请把鼠标停在 Dot 上" }
        switch session.mode {
        case .preview: return "正在试运行 · \(session.remaining(now)) 秒"
        case .armed: return "等待 Apple Pay · \(session.remaining(now)) 秒"
        case .payment: return "Apple Pay 已打开"
        case .closing: return "正在核对 Safari 布局"
        default: break
        }
        if error { return "监听中断，请重新连接" }
        if paused { return "自动避让已暂停" }
        return stream == nil ? "准备中" : "Safari 自动避让已开启"
    }

    func applicationDidFinishLaunching(_ n:Notification) {
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier:id).count > 1 {
            NSApp.terminate(nil); return
        }
        // Keep a regular window and a Dock entry, even on Macs with crowded menu bars.
        let main=NSMenu(), root=NSMenuItem(), sub=NSMenu(title:"Apple Pay Window Helper")
        main.addItem(root); root.submenu=sub
        for (name,key,command) in [("显示控制窗口","0",#selector(show)),("关闭窗口","w",#selector(NSWindow.performClose(_:))),("退出 Apple Pay Window Helper","q",#selector(quit))] {
            let row = sub.addItem(withTitle:name,action:command,keyEquivalent:key)
            if key != "w" { row.target=self }
        }
        NSApp.mainMenu=main
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        menu.autoenablesItems=false
        menu.delegate=self
        status.isEnabled=false
        menu.addItem(status)
        add(NSMenuItem(),"打开控制窗口",#selector(show))
        menu.addItem(.separator())
        add(prepare,"提前避让（60 秒）",#selector(arm))
        add(tryButton,"试运行 3 秒",#selector(preview))
        add(restore,"立即恢复 Safari",#selector(reset))
        add(locate,"定位 Dot",#selector(pin))
        add(pause,"暂停自动避让",#selector(toggle))
        menu.addItem(.separator())
        add(NSMenuItem(),"打开 Apple Pay 免扣费演示页",#selector(demo))
        add(NSMenuItem(),"退出 Apple Pay Window Helper",#selector(quit))
        item.menu=menu
        trusted=AXIsProcessTrusted()
        if trusted { listen() }
        let t=Timer(timeInterval:1.5,repeats:true) { [weak self] _ in
            guard let self, !self.quitting else { return }
            let next=AXIsProcessTrusted()
            if self.trusted != next {
                self.trusted=next
                if next {
                    if self.session.mode == .retry { self.session.release(self.now) }
                    if !self.paused && !self.sleeping { self.listen() }
                } else { self.stop() }
                self.update()
            }
        }
        t.tolerance=0.24
        RunLoop.main.add(t,forMode:.common); watcher=t
        let nc=NSWorkspace.shared.notificationCenter
        nc.addObserver(self,selector:#selector(sleep),name:NSWorkspace.willSleepNotification,object:nil)
        nc.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        update()
        DispatchQueue.main.async { self.show() }
    }
    func add(_ row:NSMenuItem,_ name:String,_ action:Selector) {
        row.title=name;row.target=self;row.action=action;menu.addItem(row)
    }
    @objc func show() {
        if panel == nil { panel=Panel(self) }
        update()
        panel?.show()
    }
    func applicationShouldHandleReopen(_ app:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        show();return false
    }
    func listen() {
        guard trusted,!sleeping,!quitting,stream == nil else { return }
        paused=false;error=false
        let s=Stream()
        stream=s
        s.onEvent={ [weak self,weak s] event,source in
            guard let self, let s, self.stream === s, !self.paused, !self.quitting else { return }
            self.session.event(event,now:self.now,source:source)
            self.update()
        }
        s.onEnd={ [weak self, weak s] in
            guard let self, let s, self.stream === s else { return }
            self.error=true; self.stop()
        }
        do { try s.start() } catch { self.error=true;stop() }
    }
    func stop() {
        stream?.stop();stream=nil
        if session.busy { session.release(now) }
        update()
    }
    @objc func sleep() { sleeping=true;stop() }
    @objc func wake() { sleeping=false; if !paused && trusted { listen() }; update() }
    @objc func toggle() {
        if paused || error { listen() } else { paused=true;stop() }
        update()
    }
    @objc func preview() { guard ready else { return }; session.start(.preview,now:now);update() }
    @objc func arm() { guard ready else { return }; session.start(.armed,now:now);update() }
    @objc func reset() { if session.needsRestore { session.release(now);update() } }
    @objc func pin() {
        guard !locating,!session.busy else { return }
        locating=true;update()
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            guard let self, !self.quitting else { return }
            self.locating=false
            if !self.session.busy { self.locator.pin() }
            self.update()
        }
    }
    @objc func ask() {
        guard !AXIsProcessTrusted() else { return }
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    @objc func demo() {
        guard !session.busy, let url=URL(string:"https://applepaydemo.apple.com/"),
              let safari=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Safari") else { return }
        NSWorkspace.shared.open([url],withApplicationAt:safari,configuration:NSWorkspace.OpenConfiguration())
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        if quitting { return .terminateLater }
        quitting=true;paused=true;stop()
        return session.timerNeeded ? .terminateLater : .terminateNow
    }
    func applicationWillTerminate(_ n:Notification) { stream?.stop() }
    func menuWillOpen(_ menu:NSMenu) { update() }
    func pulse() {
        session.tick(now)
        update()
        if quitting && !session.timerNeeded {
            if session.mode == .retry {
                quitting=false
                NSApp.reply(toApplicationShouldTerminate:false)
                show()
            } else { NSApp.reply(toApplicationShouldTerminate:true) }
        }
    }
    func update() {
        guard item != nil else { return }
        if session.timerNeeded {
            if timer == nil {
                let t=Timer(timeInterval:0.12,repeats:true) { [weak self] _ in self?.pulse() }
                t.tolerance=0.02
                RunLoop.main.add(t,forMode:.common);timer=t
            }
        } else { timer?.invalidate();timer=nil }
        let symbol = !trusted || error || session.mode == .retry ? "exclamationmark.triangle" :
           (locating ? "scope" : (paused ? "pause.circle" : (session.busy ? "rectangle.compress.vertical" : "pawprint.fill")))
        if symbol != oldSymbol {
            let image=NSImage(systemSymbolName:symbol,accessibilityDescription:"Apple Pay Window Helper")
            image?.isTemplate=true
            item.button?.image=image
            item.button?.title=image == nil ? "DP" : ""
            oldSymbol=symbol
        }
        status.title=headline
        item.button?.toolTip="Apple Pay Window Helper · " + headline
        prepare.isEnabled=ready;tryButton.isEnabled=ready
        locate.isEnabled = !session.busy && !locating && trusted
        restore.isEnabled=session.needsRestore
        pause.title=error ? "重新连接" : (paused ? "继续自动避让" : "暂停自动避让")
        pause.isEnabled=trusted && !locating
        panel?.render()
    }
}

@main struct Main {
    static func main() {
        let app=NSApplication.shared
        let c=App()
        app.setActivationPolicy(.regular)
        app.delegate=c
        withExtendedLifetime(c) { app.run() }
    }
}
