import AppKit

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let panelControl=DotWindow()
    let journal=Journal()
    lazy var journey=Journey(panelControl,journal)
    lazy var reference=PetReference.existing()
    var now: Double { ProcessInfo.processInfo.systemUptime }
    var paused=false, asleep=false, quitting=false, error=false, older=false
    var trusted=false, canCapture=false
    var locating=false
    var pinMessage=""
    var stream: Stream?
    var pulseTimer: Timer?, watcher: Timer?
    var panel: Panel?
    let menu=NSMenu()
    var statusItem: NSStatusItem!
    let status = NSMenuItem(), testButton = NSMenuItem(), restoreButton = NSMenuItem()
    let pauseButton=NSMenuItem(), locateButton=NSMenuItem()
    var oldSymbol=""
    var busy: Bool { locating || journey.busy }
    var hasAnchor: Bool { panelControl.anchor != nil }
    // Cache status for drawing. Movement always performs fresh identity checks.
    private(set) var hasLivePin=false
    var usable: Bool { hasLivePin && (hasAnchor || (reference != nil && canCapture)) }
    var enabled: Bool { trusted && usable && !older && !paused && !asleep && !quitting && !error && !locating }
    var ready: Bool { enabled && !busy && stream != nil }
    var headline: String {
        if journey.phase == .retry { return "Dot 尚未回到原位" }
        if journey.phase == .restoring || journey.returningSoon && journey.busy { return "正在移回 Dot" }
        if locating { return "请把指针停在 Dot 中心" }
        if journey.preview { return "试运行 · 3 秒后移回" }
        if journey.busy { return "Apple Pay 已打开" }
        if older { return "请先退出旧版工具" }
        if !trusted { return "需要辅助功能权限" }
        if !usable { return "请定位 Dot" }
        if error { return "监听中断" }
        if paused { return "自动移位已暂停" }
        return stream == nil ? "正在准备" : "Dot 自动移位已开启"
    }
    var hint: String {
        if locating { return "停留 3 秒，无需点击。只记录这一次指针相对悬浮窗的位置。" }
        if journey.phase == .retry {
            return "请让原来的 Dot 重新可见，检查辅助功能权限和显示器连接，再点「立即移回」。"
        }
        if older { return "检测到另一个旧版 Apple Pay Window Helper。退出旧版后本版会自动接管。" }
        if !trusted { return "在系统设置的「隐私与安全性 → 辅助功能」中允许 Apple Pay Window Helper。更新后可能需要重新添加。" }
        if !usable { return "点「定位 Dot」，把指针放到小黄鸡中心等 3 秒。手动定位无需录屏权限。" }
        if error { return "请点「重新连接」。如果仍未恢复，退出并重新打开工具。" }
        if journey.occlusion == "系统报告有遮挡" && !journey.preview {
            return "付款界面仍有遮挡。将 Dot 移到左上角并不保证出现触控 ID。"
        }
        return "Apple Pay 弹出时移到当前屏幕左上角，付款结束或取消后移回。Safari 的大小和位置保持不变。"
    }
    func applicationDidFinishLaunching(_ n:Notification) {
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier:id)
            .contains(where:{$0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated}) {
            NSApp.terminate(nil); return
        }
        let main=NSMenu(), root=NSMenuItem(), sub=NSMenu(title:"Apple Pay Window Helper")
        main.addItem(root); root.submenu=sub
        for (name,key,action) in [("显示控制窗口","0",#selector(show)),("关闭窗口","w",#selector(NSWindow.performClose(_:))),("退出 Apple Pay Window Helper","q",#selector(quit))] {
            let item=sub.addItem(withTitle:name,action:action,keyEquivalent:key)
            if key != "w" { item.target=self }
        }
        NSApp.mainMenu=main
        statusItem=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        menu.autoenablesItems=false
        menu.delegate=self
        status.isEnabled=false
        menu.addItem(status)
        add(NSMenuItem(),"显示控制窗口",#selector(show))
        menu.addItem(.separator())
        add(testButton,"试运行 3 秒",#selector(preview))
        add(restoreButton,"立即移回 Dot",#selector(reset))
        add(locateButton,"定位 Dot",#selector(pin))
        add(pauseButton,"暂停自动移位",#selector(toggle))
        menu.addItem(.separator())
        add(NSMenuItem(),"打开 Apple Pay 免扣费演示页",#selector(demo))
        add(NSMenuItem(),"退出工具",#selector(quit))
        statusItem.menu=menu
        if let p=journal.load() {
            if p.key==panelControl.key {
                journey.recover(p,now:now)
            } else { journal.clear() }
        }
        refresh()
        let timer=Timer(timeInterval:1.8,repeats:true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer,forMode:.common)
        watcher=timer
        let nc=NSWorkspace.shared.notificationCenter
        nc.addObserver(self,selector:#selector(sleep),name:NSWorkspace.willSleepNotification,object:nil)
        nc.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        nc.addObserver(self,selector:#selector(changed),name:NSWorkspace.didLaunchApplicationNotification,object:nil)
        nc.addObserver(self,selector:#selector(changed),name:NSWorkspace.didTerminateApplicationNotification,object:nil)
        DispatchQueue.main.async {
            if NSApp.isActive || !self.ready { self.show() }
            else { self.panel=Panel(self);self.update();self.panel?.showInBackground() }
        }
    }
    func add(_ item:NSMenuItem,_ name:String,_ action:Selector) {
        item.title=name; item.target=self; item.action=action; menu.addItem(item)
    }
    @objc func show() {
        if panel == nil { panel=Panel(self) }
        update()
        panel?.show()
    }
    func applicationShouldHandleReopen(_ app:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        show(); return false
    }
    @objc func changed() { refresh() }
    func refresh() {
        guard !quitting else { return }
        let previouslyTrusted=trusted
        trusted=AXIsProcessTrusted()
        hasLivePin=panelControl.livePin
        older=["io.github.Arnold119-0.WindowHelper.AX.Safari23"].contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier:id).contains { !$0.isTerminated }
        }
        if !journey.busy {
            canCapture = !hasAnchor && hasLivePin && reference != nil && CGPreflightScreenCaptureAccess()
        }
        if !previouslyTrusted && trusted && journey.phase == .retry { journey.release(now) }
        else if journey.phase == .retry { journey.checkRetry(now) }
        if !enabled {
            if stream != nil { stop() }
        } else if stream == nil && !journey.busy { listen() }
        update()
    }
    func listen() {
        guard enabled,stream == nil else { return }
        let s=Stream()
        stream=s
        s.onEvent={ [weak self,weak s] event,id in
            guard let self, let s, self.stream === s, self.enabled else { return }
            if event == .start { self.pinMessage="" }
            self.journey.event(event,id:id,now:self.now)
            self.update()
        }
        s.onEnd={ [weak self,weak s] in
            guard let self,let s,self.stream === s else { return }
            self.error=true
            self.stop()
        }
        do { try s.start() } catch { self.error=true; stop() }
    }
    func stop() {
        stream?.stop()
        stream=nil
        journey.release(now)
        update()
    }
    @objc func sleep() { asleep=true; stop() }
    @objc func wake() {
        asleep=false
        if journey.phase == .retry { journey.release(now) }
        refresh()
    }
    @objc func toggle() {
        guard !locating else { return }
        if paused || error { paused=false; error=false; refresh() }
        else { paused=true; stop() }
    }
    @objc func reset() { if journey.busy { journey.release(now);update() } }
    @objc func preview() {
        guard ready else { return }
        pinMessage=""
        journey.tryPreview(now:now)
        update()
    }
    @objc func pin() {
        guard !busy,!quitting else { return }
        locating=true
        pinMessage="请把指针放在 Dot 中间"
        refresh()
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            guard let self,!self.quitting else { return }
            self.locating=false
            if !self.asleep && self.panelControl.pin() {
                self.pinMessage="已定位 Dot · 按指针位置校准"
            } else { self.pinMessage="未找到唯一的悬浮窗，原定位未变" }
            self.refresh()
        }
    }
    @objc func ask() {
        guard (!busy || journey.phase == .retry),!trusted else { return }
        let options=[kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _=AXIsProcessTrustedWithOptions(options)
        refresh()
    }
    @objc func demo() {
        guard ready, let url=URL(string:"https://applepaydemo.apple.com/"),
              let safari=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Safari") else { return }
        NSWorkspace.shared.open([url],withApplicationAt:safari,configuration:NSWorkspace.OpenConfiguration())
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateLater }
        quitting=true
        watcher?.invalidate()
        paused=true
        stop()
        return journey.timerNeeded ? .terminateLater : .terminateNow
    }
    func applicationWillTerminate(_ n:Notification) { stream?.stop() }
    func menuWillOpen(_ menu:NSMenu) { update() }

    // At most one request per payment. An old result cannot move a new panel.
    func locate() {
        guard enabled, journey.needsLookup, !panelControl.dragging,
              let ticket=journey.takeTicket() else { return }
        guard let box=panelControl.selected() else {
            journey.fail(ticket,"没有找到原来的 Dot，请重新定位",now:now); return
        }
        if let anchor=panelControl.anchor {
            guard let frame=anchor.footprint(in:box.frame) else {
                journey.fail(ticket,"悬浮窗大小已变化，请重新定位",now:now); return
            }
            apply(ticket,box,frame,"鼠标定位 · 本次未截屏")
        } else if canCapture, let ref=reference {
            WindowShot.take(box,matcher:ref.matcher,valid:{ [weak self] in
                guard let self else { return false }
                return self.enabled && self.journey.valid(ticket,self.now) && self.panelControl.same(box)
            },done:{ [weak self] result in
                guard let self, self.enabled, self.journey.valid(ticket,self.now) else { return }
                switch result {
                case .found(let rect): self.apply(ticket,box,rect,"本机轮廓匹配 · 已识别 Dot")
                case .failed(let reason): self.journey.fail(ticket,reason,now:self.now)
                }
                self.update()
            })
        } else { journey.fail(ticket,"请重新定位 Dot",now:now) }
    }
    func apply(_ ticket:Int,_ box:FloatBox,_ frame:CGRect,_ note:String) {
        guard enabled, journey.valid(ticket,now), panelControl.same(box),
              let move=MovePlan.make(box:box,pet:frame,screens:panelControl.screens) else {
            journey.fail(ticket,"无法确认 Dot 在当前屏幕内，未移动",now:now); return
        }
        panelControl.resolve(box,valid:{ [weak self] in
            guard let self else { return false }
            return self.enabled && self.journey.valid(ticket,self.now)
        },done:{ [weak self] ok in
            guard let self else { return }
            if ok { self.journey.accept(ticket,plan:move,note:note,now:self.now) }
            else { self.journey.fail(ticket,"未找到唯一且可移动的 Dot 窗口",now:self.now) }
            self.update()
        })
    }
    func pulse() {
        journey.tick(now)
        if journey.needsLookup { locate() }
        update()
        if quitting && !journey.timerNeeded { NSApp.reply(toApplicationShouldTerminate:true) }
    }
    func update() {
        guard statusItem != nil else { return }
        if journey.timerNeeded {
            if pulseTimer == nil {
                let t=Timer(timeInterval:0.08,repeats:true) { [weak self] _ in self?.pulse() }
                t.tolerance=0.01
                RunLoop.main.add(t,forMode:.common);pulseTimer=t
            }
        } else { pulseTimer?.invalidate();pulseTimer=nil }
        let symbol = !trusted || !usable || error || journey.phase == .retry ? "exclamationmark.triangle" :
            (locating ? "scope" : (paused ? "pause.circle" : (journey.busy ? "arrow.up.left" : "pawprint.fill")))
        if oldSymbol != symbol {
            let icon=NSImage(systemSymbolName:symbol,accessibilityDescription:"Apple Pay Window Helper")
            icon?.isTemplate=true
            statusItem.button?.image=icon
            statusItem.button?.title=icon == nil ? "DP" : ""
            oldSymbol=symbol
        }
        status.title=headline
        statusItem.button?.toolTip="Apple Pay Window Helper · " + headline
        testButton.isEnabled=ready
        restoreButton.isEnabled=journey.busy
        locateButton.isEnabled = !busy
        pauseButton.title=error ? "重新连接" : (paused ? "继续自动移位" : "暂停自动移位")
        pauseButton.isEnabled = !locating
        panel?.render()
    }
}

@main struct Main {
    static func main() {
        let app=NSApplication.shared
        let controller=App()
        app.setActivationPolicy(.regular)
        app.delegate=controller
        withExtendedLifetime(controller) { app.run() }
    }
}
