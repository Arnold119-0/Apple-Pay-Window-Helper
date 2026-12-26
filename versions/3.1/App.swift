import AppKit

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let panelControl=DotWindow()
    let journal=Journal()
    lazy var journey=Journey(panelControl,journal)
    lazy var pair=Pair(journey) { [weak self] move,automatic in
        guard let self,self.enabled else { return .skip("未启动调整") }
        switch SafariTarget.prepare(automatic:automatic,locator:self.panelControl) {
        case .skip(let why): return .skip(why)
        case .wait(let why): return .retryHost(why)
        case .window(let host): return host.makePlan(move,automatic:automatic)
        }
    }
    lazy var reference=PetReference.existing()
    var now: Double { ProcessInfo.processInfo.systemUptime }
    var paused=false, asleep=false, quitting=false, error=false, older=false
    var trusted=false, canCapture=false
    var locating=false
    var pinMessage=""
    var stream: Stream?
    var pulseTimer: Timer?, watcher: Timer?
    private var samplePending=false
    var panel: Panel?
    let menu=NSMenu()
    var statusItem: NSStatusItem!
    let status = NSMenuItem(), testButton = NSMenuItem(), restoreButton = NSMenuItem()
    let pauseButton=NSMenuItem(), locateButton=NSMenuItem()
    var oldSymbol=""
    var busy: Bool { locating || pair.busy }
    var hasAnchor: Bool { panelControl.anchor != nil }
    // Cache status for drawing. Movement always performs fresh identity checks.
    private(set) var hasLivePin=false
    var usable: Bool { hasLivePin && (hasAnchor || (reference != nil && canCapture)) }
    var enabled: Bool { trusted && usable && !older && !paused && !asleep && !quitting && !error && !locating }
    var maySearch: Bool { !busy && !quitting && !paused && !asleep && !older && !error }
    var ready: Bool { enabled && !busy && stream != nil }
    var headline: String {
        if pair.needsRetry { return "尚未确认回位" }
        if journey.phase == .restoring || journey.returningSoon && journey.busy || !journey.busy && pair.resizing { return "正在恢复 Dot 和 Safari" }
        if journey.armed { return "已提前避让 · 等待 Apple Pay" }
        if locating { return "请把指针停在 Dot 中心" }
        if journey.preview { return "试运行 · 3 秒后移回" }
        if journey.busy { return "Apple Pay 已打开" }
        if older { return "请先退出旧版工具" }
        if !trusted { return "需要辅助功能权限" }
        if error { return "监听中断" }
        if paused { return "自动移位已暂停" }
        if !usable {
            if !hasAnchor { return "请定位 Dot" }
            switch panelControl.status {
            case .legacy: return "请完成一次升级校准"
            case .ambiguous: return "发现多个相似窗口"
            case .hidden, .waiting: return "等待 Dot 出现"
            default: return "正在自动识别 Dot"
            }
        }
        return stream == nil ? "正在准备" : "Dot 自动移位已开启"
    }
    var hint: String {
        if locating { return "停留 3 秒，无需点击。只记录这一次指针相对悬浮窗的位置。" }
        if pair.needsRetry {
            if !trusted { return "还原需要辅助功能权限。授权后会重新核对原窗口。" }
            return "原位仍保留。请让原窗口可见，点「立即恢复」。若已自己拖好 Dot，可选「保留现位」。"
        }
        if older { return "检测到另一个旧版 Apple Pay Window Helper。退出旧版后本版会自动接管。" }
        if !trusted { return "在系统设置的「隐私与安全性 → 辅助功能」中允许 Apple Pay Window Helper。更新后可能需要重新添加。" }
        if error { return "请点「重新连接」。如果仍未恢复，退出并重新打开工具。" }
        if paused { return "点「继续自动移位」后，会自动查找已校准的 Dot。" }
        if !usable {
            if !hasAnchor { return "点「定位 Dot」，把指针放到小黄鸡中心等 3 秒。只需校准一次，无需录屏。" }
            switch panelControl.status {
            case .legacy: return "旧版定位缺少窗口层级，原窗口已关闭。请点「重新定位 Dot」校准一次，之后将自动识别。"
            case .ambiguous: return "已暂停移位。收起其他悬浮窗后会自动重试，也可以手动定位 Dot。"
            case .notMovable, .incompatible: return "将继续自动重试。如果已更换宠物或调整过大小，请重新定位 Dot。"
            default: return "已保存定位信息。打开 ChatGPT 并显示 Dot 后，工具会自动识别，不用再指认。"
            }
        }
        if journey.occlusion == "系统报告有遮挡" && !journey.preview {
            return "系统报告过遮挡。如果没有触控 ID，请先取消，点「提前避让」后再试。"
        }
        return "Apple Pay 弹出时，Dot 移到左上角，Safari 避开整个透明窗并留 20 像素。结束后分别恢复。"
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
        add(restoreButton,"立即恢复 Dot 和 Safari",#selector(reset))
        add(locateButton,"定位 Dot",#selector(pin))
        add(pauseButton,"暂停自动移位",#selector(toggle))
        menu.addItem(.separator())
        add(NSMenuItem(),"打开 Apple Pay 免扣费演示页",#selector(demo))
        add(NSMenuItem(),"退出工具",#selector(quit))
        statusItem.menu=menu
        if let p=journal.load() {
            if p.key==panelControl.key && panelControl.livePin {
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
            if NSApp.isActive || !self.trusted || !self.hasAnchor || self.pair.needsRetry { self.show() }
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
        older=["io.github.Arnold119-0.WindowHelper.AX.Safari23"].contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier:id).contains { !$0.isTerminated }
        }
        hasLivePin=panelControl.refreshPin(now:now,trusted:trusted,allowed:{ [weak self] in
            self?.maySearch == true
        },updated:{ [weak self] matched in
            guard let self else { return }
            if matched { self.pinMessage=self.panelControl.status.label }
            self.refresh()
        })
        if maySearch && panelControl.status == .stabilizing && !samplePending {
            samplePending=true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.45) { [weak self] in
                guard let self else { return }
                self.samplePending=false
                if self.maySearch && self.panelControl.status == .stabilizing { self.refresh() }
            }
        }
        if !pair.busy {
            canCapture = !hasAnchor && hasLivePin && reference != nil && CGPreflightScreenCaptureAccess()
        }
        if !previouslyTrusted && trusted && pair.needsRetry { pair.release(now) }
        else if pair.needsRetry { pair.checkRetry(now) }
        SafariTarget.monitor(enabled)
        if !enabled {
            if stream != nil { stop(keepSearch:maySearch && trusted) }
        } else if stream == nil && !journey.busy { listen() }
        update()
    }
    func listen() {
        guard enabled,stream == nil else { return }
        let s=Stream()
        stream=s
        s.onEvent={ [weak self,weak s] event,id in
            guard let self, let s, self.stream === s, self.enabled else { return }
            if event == .start { self.pinMessage=""; SafariTarget.starting(self.now,source:id) }
            self.pair.event(event,id:id,now:self.now)
            self.update()
        }
        s.onEnd={ [weak self,weak s] in
            guard let self,let s,self.stream === s else { return }
            self.error=true
            self.stop()
        }
        do { try s.start() } catch { self.error=true; stop() }
    }
    func stop(keepSearch:Bool=false) {
        if !keepSearch { panelControl.cancelSearch() }
        SafariTarget.monitor(false)
        stream?.stop()
        stream=nil
        pair.release(now)
        update()
    }
    @objc func sleep() { asleep=true; stop() }
    @objc func wake() {
        asleep=false
        if pair.needsRetry { pair.release(now) }
        refresh()
    }
    @objc func toggle() {
        guard !locating else { return }
        if paused || error { paused=false; error=false; refresh() }
        else { paused=true; stop() }
    }
    @objc func reset() { if pair.busy { pair.release(now,requested:true);update() } }
    @objc func arm() {
        guard ready else { return }
        pinMessage=""
        journey.tryPreview(now:now,arm:true)
        update()
    }
    @objc func preview() {
        if journey.phase == .retry { journey.keepCurrent(now); update();return }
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
        guard (!busy || pair.needsRetry),!trusted else { return }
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
        return pair.timerNeeded ? .terminateLater : .terminateNow
    }
    func applicationWillTerminate(_ n:Notification) { stream?.stop() }
    func menuWillOpen(_ menu:NSMenu) { update() }

    // At most one request per payment. An old result cannot move a new panel.
    func locate() {
        guard enabled, journey.needsLookup, !panelControl.dragging,
              let ticket=journey.takeTicket() else { return }
        guard let box=panelControl.selected() else {
            journey.fail(ticket,"正在等待 Dot 窗口",now:now); return
        }
        if let anchor=panelControl.anchor {
            guard let frame=anchor.footprint(in:box.frame) else {
                journey.fail(ticket,"悬浮窗大小已变化，请重新定位",now:now); return
            }
            apply(ticket,box,frame,panelControl.automaticallyFound ? "自动找回 · 未截屏" : "鼠标定位 · 未截屏")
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
        pair.tick(now)
        if journey.needsLookup && !pair.resizing { locate() }
        update()
        if quitting && !pair.timerNeeded { NSApp.reply(toApplicationShouldTerminate:true) }
    }
    func update() {
        guard statusItem != nil else { return }
        if pair.timerNeeded {
            if pulseTimer == nil {
                let t=Timer(timeInterval:0.08,repeats:true) { [weak self] _ in self?.pulse() }
                t.tolerance=0.01
                RunLoop.main.add(t,forMode:.common);pulseTimer=t
            }
        } else { pulseTimer?.invalidate();pulseTimer=nil }
        let symbol = !trusted || !usable || error || pair.needsRetry ? "exclamationmark.triangle" :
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
        restoreButton.isEnabled=pair.busy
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
