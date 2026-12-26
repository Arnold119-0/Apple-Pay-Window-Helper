import AppKit
import Foundation

// Hiding is reversible and does not quit the client, change its pet preference,
// send input to any app, or bring it to the front when restored.
extension NSRunningApplication: Host {}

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
    lazy var engine = Engine { [weak self] in self?.client }
    var client: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: appID).first { !$0.isTerminated }
    }
    var stream: Stream?
    var ticker: Timer?
    var quitting = false
    var paused = false
    var streamFailed = false
    var previewUntil: Double?
    var lastImage = ""
    let menu = NSMenu()
    var item: NSStatusItem!
    let status = NSMenuItem(), note = NSMenuItem(), toggle = NSMenuItem()
    let preview = NSMenuItem(), reset = NSMenuItem()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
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
        menu.addItem(.separator())
        add(toggle, "暂停自动避让", #selector(toggleWatch))
        add(preview, "试一下隐藏与恢复（3 秒）", #selector(tryIt))
        add(reset, "立即恢复 ChatGPT", #selector(restore))
        menu.addItem(.separator())
        add(NSMenuItem(), "打开 Apple Pay 免扣费测试页…", #selector(demo))
        add(NSMenuItem(), "工作原理与隐私…", #selector(info))
        menu.addItem(.separator())
        add(NSMenuItem(), "退出 Apple Pay Window Helper", #selector(quit))
        item.menu = menu
        begin()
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
        streamFailed = false
        paused = false
        let observer = Stream()
        stream = observer
        observer.onEvent = { [weak self] event in
            guard let self, !self.paused else { return }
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
    @objc func afterWake() { if !paused && stream == nil { begin() } }
    @objc func toggleWatch() {
        if paused || streamFailed { begin() }
        else { paused = true; stop("已暂停") }
    }
    @objc func tryIt() {
        guard !engine.active, !paused, !streamFailed, client?.isHidden == false else { return }
        let t = now
        previewUntil = t + 3.7
        engine.receive(.start, now:t)
        engine.receive(.blocked, now:t)
        refresh()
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
        付款窗口持续被遮挡时，临时隐藏 ChatGPT 和悬浮宠物。付款成功或取消后恢复窗口。ChatGPT 继续运行，已手动隐藏的应用不会被主动显示。

        本机只筛选 macOS 的付款界面状态事件。工具不读取卡号、金额或网页，不截图，不点击支付，不存储事件，也不联网。测试页仅在你选择打开时由浏览器访问。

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
            engine.release(client?.isHidden == true ? "试运行结束" : "未能持续隐藏，请手动隐藏 Dot",now:now)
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
        let warning = streamFailed || engine.phase == .failed || (previewUntil == nil && engine.isBlocked)
        let icon = warning ? "exclamationmark.triangle" : (paused ? "pause.circle" : (engine.active ? "moon.fill" : "pawprint.fill"))
        if icon != lastImage {
            let img = NSImage(systemSymbolName:icon,accessibilityDescription:"Apple Pay Window Helper")
            img?.isTemplate = true
            item.button?.image = img
            if img == nil { item.button?.title = "DP" }
            lastImage = icon
        }
        let text: String
        if streamFailed { text = "事件流不可用，请重试" }
        else if paused { text = "自动避让已暂停" }
        else if previewUntil != nil { text = "试运行 · 即将恢复" }
        else if engine.phase == .failed { text = "请手动恢复 ChatGPT" }
        else if engine.active { text = engine.phase == .restoring ? "即将恢复" : "Apple Pay 窗口已打开" }
        else { text = "自动避让已开启" }
        status.title = text
        note.title = previewUntil != nil ? "仅测试窗口，未触发付款" : engine.note
        item.button?.toolTip = "Apple Pay Window Helper · " + text
        toggle.title = streamFailed ? "重新连接系统事件" : (paused ? "继续自动避让" : "暂停自动避让")
        reset.isEnabled = engine.needsRestore
        preview.isEnabled = !paused && !streamFailed && !engine.active && client?.isHidden == false
    }
}

@main struct Main {
    static func main() {
        let app = NSApplication.shared
        let controller = Controller()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
