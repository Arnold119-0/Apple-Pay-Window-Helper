import AppKit
import Foundation

final class Stream {
    private let task = Process()
    private let pipe = Pipe()
    var onEvent: ((PayEvent) -> Void)?
    var onEnd: (() -> Void)?

    func start() throws {
        task.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        task.arguments = ["stream", "--style", "ndjson", "--level", "default",
                          "--predicate", PayEvent.predicate]
        task.environment = ["PATH":"/usr/bin:/bin", "NSUnbufferedIO":"YES", "LANG":"en_US.UTF-8"]
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        try task.run()
        let output = pipe.fileHandleForReading
        DispatchQueue.global(qos:.utility).async { [weak self] in
            defer { DispatchQueue.main.async { [weak self] in self?.onEnd?() } }
            var buffer = Data()
            var bytes = [UInt8](repeating:0,count:16384)
            while true {
                let count = bytes.withUnsafeMutableBytes { raw in
                    Darwin.read(output.fileDescriptor, raw.baseAddress, raw.count)
                }
                if count < 0 && errno == EINTR { continue }
                if count <= 0 { return }
                buffer.append(contentsOf:bytes.prefix(count))
                while let i = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<i])
                    buffer.removeSubrange(...i)
                    if let event = PayEvent.parse(line) {
                        DispatchQueue.main.async { [weak self] in self?.onEvent?(event) }
                    }
                }
                if buffer.count > 131072 { buffer.removeAll() }
            }
        }
    }
    func stop() {
        onEnd = nil
        onEvent = nil
        if task.isRunning { task.terminate() }
    }
    deinit { stop() }
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let appID = "com.openai.codex"
    var now: Double { ProcessInfo.processInfo.systemUptime }
    lazy var engine = Engine { [weak self] in PetWindow.target(self?.client) }
    var client: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: appID).first { !$0.isTerminated }
    }
    var permissionTimer: Timer?
    var trusted = false
    var locating = false
    let allow = NSMenuItem(), selectPet = NSMenuItem(), detail = NSMenuItem()
    var stream: Stream?
    var ticker: Timer?
    var quitting = false
    var paused = true
    var streamFailed = false
    var previewUntil: Double?
    var lastImage = ""
    var controls: Controls?
    let menu = NSMenu()
    @objc func showPanel() {
        if controls == nil { controls = Controls(self) }
        controls?.update()
        controls?.show()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }
    var item: NSStatusItem!
    let status = NSMenuItem(), note = NSMenuItem(), toggle = NSMenuItem()
    let preview = NSMenuItem(), reset = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        let main = NSMenu()
        let root = NSMenuItem()
        main.addItem(root)
        let appMenu = NSMenu(title:"Apple Pay Window Helper")
        root.submenu = appMenu
        for (title,key,selector) in [("显示控制窗口","0",#selector(showPanel)),("工作原理与隐私…","",#selector(info)),("关闭窗口","w",#selector(NSWindow.performClose(_:))),("退出 Apple Pay Window Helper","q",#selector(quit))] {
            let command = appMenu.addItem(withTitle:title,action:selector,keyEquivalent:key)
            if key != "w" { command.target = self }
        }
        NSApp.mainMenu = main
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        menu.autoenablesItems = false
        menu.delegate = self
        let title = NSMenuItem()
        title.attributedTitle = NSAttributedString(string: "Apple Pay Window Helper",attributes: [.font:NSFont.boldSystemFont(ofSize:14)])
        title.isEnabled = false
        menu.addItem(title)
        for row in [status,note] {
            row.isEnabled = false
            menu.addItem(row)
        }
        detail.isEnabled = false
        menu.addItem(detail)
        menu.addItem(.separator())
        add(NSMenuItem(),"打开控制窗口…",#selector(showPanel))
        add(allow,"允许辅助功能…",#selector(ask))
        add(selectPet,"定位 Dot（3 秒后读取鼠标位置）",#selector(locate))
        add(toggle, "暂停自动避让", #selector(toggleWatch))
        add(preview, "试一下隐藏与恢复（3 秒）", #selector(tryIt))
        add(reset, "立即恢复 Dot", #selector(restore))
        menu.addItem(.separator())
        add(NSMenuItem(), "打开 Apple Pay 免扣费测试页…", #selector(demo))
        add(NSMenuItem(), "工作原理与隐私…", #selector(info))
        menu.addItem(.separator())
        add(NSMenuItem(), "退出 Apple Pay Window Helper", #selector(quit))
        item.menu = menu
        trusted = AXIsProcessTrusted()
        refresh()
        let t = Timer(timeInterval:2,repeats:true) { [weak self] _ in
            guard let self, !self.quitting else { return }
            let permission = AXIsProcessTrusted()
            if permission != self.trusted {
                self.trusted = permission
                if !permission { self.stop("授权已关闭") }
                else if !self.paused { self.begin() }
                self.refresh()
            }
        }
        t.tolerance = 0.4
        RunLoop.main.add(t,forMode:.common)
        permissionTimer = t
        DispatchQueue.main.async { self.showPanel() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(beforeSleep),
                  name:NSWorkspace.willSleepNotification, object:nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector:#selector(afterWake),
                  name:NSWorkspace.didWakeNotification, object:nil)
    }
    func add(_ row: NSMenuItem, _ text:String, _ action:Selector) {
        row.title = text
        row.action = action
        row.target = self
        menu.addItem(row)
    }
    func begin() {
        guard trusted && stream == nil else { refresh(); return }
        streamFailed = false
        paused = false
        let observer = Stream()
        stream = observer
        observer.onEvent = { [weak self] event in
            guard let self, !self.paused, PetWindow.chosen != nil else { return }
            if event == .start { self.previewUntil = nil }
            guard self.previewUntil == nil else { return }
            self.engine.receive(event,now:self.now)
            self.refresh()
        }
        observer.onEnd = { [weak self] in self?.failure() }
        do { try observer.start() } catch { failure() }
        refresh()
    }
    func failure() {
        streamFailed = true
        stop("事件流中断")
    }
    func stop(_ why:String) {
        stream?.stop()
        stream = nil
        previewUntil = nil
        if engine.active { engine.release(why, now:now) }
        refresh()
    }
    @objc func beforeSleep() { stop("电脑休眠") }
    @objc func afterWake() { if trusted && !paused && stream == nil { begin() } }
    @objc func toggleWatch() {
        if paused || streamFailed { guard PetWindow.chosen != nil else { return }; begin() }
        else { paused = true; stop("已暂停") }
    }
    @objc func tryIt() {
        guard !engine.active, trusted, !paused, !streamFailed else { return }
        guard PetWindow.target(client) != nil else { report(PetWindow.detail); return }
        let t = now
        previewUntil = t + 3.7
        engine.receive(.start, now:t, preview:true)
        engine.receive(.blocked, now:t)
        refresh()
    }
    func report(_ text:String) {
        let a = NSAlert()
        a.messageText = "Apple Pay Window Helper"
        a.informativeText = text
        a.addButton(withTitle:"好")
        NSApp.activate(ignoringOtherApps:true)
        a.runModal()
    }
    @objc func ask() {
        guard !AXIsProcessTrusted() else { return }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    @objc func locate() {
        guard !locating && !engine.active && trusted else { return }
        PetWindow.chosen = nil
        PetWindow.detail = ""
        locating = true
        refresh()
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            guard let self else { return }
            self.locating = false
            defer { self.refresh() }
            guard !self.engine.active, self.trusted else { return }
            guard let app = self.client else { self.report("未找到运行中的 ChatGPT，请先让 Dot 出现在桌面。"); return }
            let pid = app.processIdentifier
            let pos = NSEvent.mouseLocation
            let p = CGPoint(x:pos.x,y:CGDisplayBounds(CGMainDisplayID()).height-pos.y)
            let targets = FloatingFrame.visible(pid).filter { $0.rect.contains(p) }
            guard targets.count == 1, let t = targets.first else {
                self.report("鼠标下没有唯一的 ChatGPT 悬浮窗。请让 Dot 显示在桌面上，关闭其他悬浮窗后重试。")
                return
            }
            PetWindow.chosen = (pid,t.id)
            let found = PetWindow.target(app)
            if found == nil { PetWindow.chosen = nil }
            self.report(found == nil ? PetWindow.detail : "已定位。若正在暂停，点“继续自动避让”后再试运行。")
        }
    }
    @objc func restore() {
        previewUntil = nil
        engine.release("手动恢复", now:now)
        refresh()
    }
    @objc func demo() {
        if let url = URL(string:"https://applepaydemo.apple.com/") {
            let config = NSWorkspace.OpenConfiguration()
            if let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.Safari") {
                NSWorkspace.shared.open([url], withApplicationAt:safari, configuration:config)
            } else { NSWorkspace.shared.open(url) }
        }
    }
    @objc func info() {
        NSApp.activate(ignoringOtherApps:true)
        let a = NSAlert()
        a.messageText = "Apple Pay Window Helper  ·  Apple Pay 自动避让"
        a.informativeText = """
        付款窗口持续被挡时，尝试最小化 ChatGPT 的独立悬浮窗口。不支持最小化就停止，不改变窗口位置。成功或取消后恢复。不会隐藏整个应用。仅使用你手动定位过的置顶窗口，重启应用或重新创建窗口时需重新定位。

        本机筛选 macOS 的付款界面状态事件和 ChatGPT 窗口几何信息。工具不读取卡号、金额或网页，不截图，不点击支付，不存储事件，也不联网。测试页仅在你选择打开时由浏览器访问。

        如有其他窗口仍遮挡，请手动隐藏 Dot。系统丢失关闭通知时，可立即恢复，最长 10 分钟后自动释放。退出本工具也会尝试恢复。
        """
        a.addButton(withTitle:"知道了")
        a.runModal()
    }
    @objc func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !quitting else { return .terminateLater }
        quitting = true
        paused = true
        stop("已退出")
        return engine.active && engine.phase != .failed ? .terminateLater : .terminateNow
    }
    func applicationWillTerminate(_ n: Notification) { stream?.stop() }
    func menuWillOpen(_ menu: NSMenu) { refresh() }
    func pulse() {
        if let end = previewUntil, now >= end {
            previewUntil = nil
            engine.release(engine.needsRestore ? "试运行结束" : "未完成，请查看窗口诊断",now:now)
        }
        engine.tick(now)
        if quitting && (!engine.active || engine.phase == .failed) {
            NSApp.reply(toApplicationShouldTerminate:true)
            return
        }
        refresh()
    }
    func refresh() {
        guard let item else { return }
        if engine.active && engine.phase != .failed {
            if ticker == nil {
                let t = Timer(timeInterval:0.15,repeats:true) { [weak self] _ in self?.pulse() }
                t.tolerance = 0.03
                RunLoop.main.add(t,forMode:.common)
                ticker = t
            }
        } else { ticker?.invalidate(); ticker = nil }
        let warning = !trusted || PetWindow.chosen == nil || streamFailed || engine.phase == .failed || (previewUntil == nil && engine.isBlocked)
        let icon = locating || (trusted && PetWindow.chosen == nil && !paused && !streamFailed) ? "scope" : warning ? "exclamationmark.triangle" : (paused ? "pause.circle" : (engine.active ? "moon.fill" : "pawprint.fill"))
        if icon != lastImage {
            let img = NSImage(systemSymbolName:icon,accessibilityDescription:"Apple Pay Window Helper")
            img?.isTemplate = true
            item.button?.image = img
            if img == nil { item.button?.title = "DP" }
            lastImage = icon
        }
        let text: String
        allow.isHidden = trusted
        selectPet.isEnabled = trusted && !locating && !engine.active
        toggle.isEnabled = trusted && !locating && (!paused || PetWindow.chosen != nil)
        detail.title = PetWindow.detail
        detail.isHidden = PetWindow.detail.isEmpty
        if !trusted { text = "正在等待辅助功能授权" }
        else if locating { text = "请把鼠标移到 Dot 上" }
        else if streamFailed { text = "事件流不可用，请重试" }
        else if paused { text = "自动避让已暂停" }
        else if previewUntil != nil { text = "试运行 · 即将恢复" }
        else if engine.phase == .failed { text = "请手动恢复 Dot" }
        else if engine.active { text = engine.phase == .restoring ? "即将恢复" : "Apple Pay 窗口已打开" }
        else if PetWindow.chosen == nil { text = "请选择下方的“定位 Dot”" }
        else { text = "自动避让已开启" }
        status.title = text
        note.title = previewUntil != nil ? "仅测试窗口，未触发付款" : engine.note
        item.button?.toolTip = "Apple Pay Window Helper · " + text
        toggle.title = streamFailed ? "重新连接系统事件" : (paused ? "继续自动避让" : "暂停自动避让")
        reset.isEnabled = engine.needsRestore
        preview.isEnabled = trusted && !locating && !paused && !streamFailed && !engine.active && client != nil && PetWindow.chosen != nil
        controls?.update()
    }
}

@main struct Main {
    static func main() {
        let app = NSApplication.shared
        let controller = Controller()
        app.setActivationPolicy(.regular)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
