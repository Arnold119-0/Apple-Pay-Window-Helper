import CoreGraphics
import Foundation

enum WindowState {
    case ready(CGRect), unavailable, gone
}

protocol BrowserWindow: AnyObject {
    // Bound once, never resolve a new main window on return.
    func read() -> WindowState
    func currentPaymentHost() -> Bool
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool
    func setSize(_ size: CGSize) -> Bool
    func setOrigin(_ point: CGPoint) -> Bool
}
func nearly(_ a: CGRect, _ b: CGRect, tolerance t: CGFloat = 2) -> Bool {
    abs(a.minX - b.minX) <= t && abs(a.minY - b.minY) <= t &&
    abs(a.width - b.width) <= t && abs(a.height - b.height) <= t
}
func dims(_ r:CGRect) -> String { "\(Int(r.width.rounded())) × \(Int(r.height.rounded()))" }
struct Plan {
    let window: BrowserWindow
    let original: CGRect
    let desired: CGRect
    let dot: CGRect
}
enum Choice { case skip(String), use(Plan) }

// This object owns exactly one resize. Partial writes may be undone; user
// changes, closed windows and replacement windows must never be overwritten.
final class Session {
    enum Mode { case idle, preview, armed, payment, closing, retry }
    private(set) var mode = Mode.idle
    private(set) var action = "尚未调整"
    private(set) var occlusion = "尚未检测"
    private(set) var restore = "无待恢复窗口"
    private(set) var note = "仅在 Safari 窗口与 Dot 重叠时调整。"
    private var plan: Plan?
    private var owned = [CGRect]()
    private var expires = Double.infinity
    private var nextCheck = Double.infinity
    private var attempts = 0
    private var began = 0.0
    private var observedChange = false
    private var wrote = false
    private var triedAgain = false
    private var lastWriteDeadline = -Double.infinity
    private var paymentSource = 0
    private var successSeen = false
    private var noHostUntil = -Double.infinity
    let choose: (Bool) -> Choice
    init(choose: @escaping (Bool) -> Choice) { self.choose = choose }
    var busy:Bool { mode != .idle }
    var needsRestore:Bool { plan != nil && wrote }
    var timerNeeded:Bool { busy && mode != .retry }
    func remaining(_ time:Double) -> Int { expires.isFinite ? max(0,Int(ceil(expires - time))) : 0 }

    func start(_ kind:Mode, now:Double) {
        guard !busy, kind == .preview || kind == .armed || kind == .payment else { return }
        mode = kind
        began = now
        lastWriteDeadline = now+0.85
        expires = now + (kind == .armed ? 60 : (kind == .preview ? 3.2 : 600))
        nextCheck = now + 0.20
        action = "未调整"
        occlusion = kind == .payment ? "检测中" : (kind == .armed ? "等待 Apple Pay" : "仅试运行")
        restore = "无需恢复"
        successSeen = false
        observedChange = false
        triedAgain = false
        attempts = 0
        owned.removeAll()
        noHostUntil = -.infinity
        switch choose(kind == .payment) {
        case .skip(let why):
            note = why
            if kind != .payment { finish() }
            else { noHostUntil = now + 8 }
        case .use(let p):
            guard case .ready(let current) = p.window.read(), nearly(current,p.original),
                  kind != .payment || p.window.currentPaymentHost() else {
                note = "Safari 已切换或暂时不可调整"; finish(); return
            }
            plan = p
            wrote = true
            owned = [p.original]
            action = "正在调整 Safari"
            restore = "已记住原位置和尺寸"
            note = "仅调整刚才选中的 Safari 窗口"
            let before = ProcessInfo.processInfo.systemUptime
            change(p, from:current, to:p.desired, restoring:false)
            lastWriteDeadline += ProcessInfo.processInfo.systemUptime-before
        }
    }

    private func remember(_ r:CGRect) {
        if !owned.contains(where:{ nearly($0,r) }) { owned.append(r) }
    }
    private func ours(_ r:CGRect) -> Bool { owned.contains(where:{ nearly($0,r) }) }

    // Shrink first. On the return trip move the small window first, so an
    // expansion can't push it off screen. Read back after each individual AX call.
    private func change(_ p:Plan, from old:CGRect, to target:CGRect, restoring:Bool) {
        var current = old
        for sizing in [!restoring, restoring] {
            var expected = current
            if sizing { expected.size = target.size } else { expected.origin = target.origin }
            if nearly(current,expected) { continue }
            guard case .ready(let live) = p.window.read(), nearly(live,current) else { return }
            let ok = sizing ? p.window.setSize(target.size) : p.window.setOrigin(target.origin)
            if ok { remember(expected) }
            guard case .ready(let r) = p.window.read() else { return }
            if !nearly(r,expected) && !nearly(r,current) {
                // Only claim a synchronous size clamp; never own an unrecognised drag.
                if ok && sizing && abs(r.minX-current.minX)<=2 && abs(r.minY-current.minY)<=2 &&
                    r.width <= p.original.width+2 && r.height <= p.original.height+2 {
                    remember(r)
                }
                return
            }
            if !nearly(r,expected) { return }
            remember(r)
            current = r
        }
        if !restoring && nearly(current,target) {
            // Once both writes landed, the transient frame is not ours anymore.
            owned = [p.original,current]
        }
    }

    func event(_ e:PayEvent, now:Double, source:Int = 0) {
        if e == .start {
            if mode == .idle { start(.payment,now:now); paymentSource = source; return }
            guard mode != .retry else { return }
            if mode == .payment, plan != nil, source != paymentSource { return }
            if plan == nil { finish(); start(.payment,now:now); paymentSource = source; return }
            guard let p = plan, p.window.currentPaymentHost() else { return }
            // Keep the very first frame across consecutive sheets.
            paymentSource = source
            mode = .payment
            expires = now + 600
            nextCheck = now + 0.16
            attempts = 0
            successSeen = false
            occlusion = "检测中"
            return
        }
        guard source == paymentSource, mode == .payment || mode == .closing else { return }
        switch e {
        case .clear, .blocked:
            if mode == .payment { occlusion = e == .clear ? "已确认无遮挡" : "系统报告有遮挡" }
        case .cancel, .stop, .success:
            if mode == .closing {
                if e == .success && !successSeen {
                    successSeen = true
                    nextCheck = max(nextCheck,now + 1.4)
                }
                return
            }
            successSeen = e == .success
            if occlusion == "检测中" { occlusion = "未收到遮挡结果" }
            if plan == nil { finish(); return }
            mode = .closing
            nextCheck = now + (successSeen ? 1.4 : 0.48)
            restore = "等待付款窗口关闭"
        case .start: break
        }
    }

    func tick(_ now:Double) {
        guard timerNeeded else { return }
        if mode != .closing && now >= expires { release(now); return }
        if plan == nil {
            if now >= noHostUntil { finish() }
            return
        }
        guard now >= nextCheck else { return }
        if mode == .closing { release(now); return }
        guard let p = plan else { return }
        nextCheck = now + 0.34
        switch p.window.read() {
        case .unavailable: return
        case .gone: lost()
        case .ready(let r):
            guard ours(r) else { userChanged(); return }
            if nearly(r,p.original) {
                if observedChange {
                    restore = "原位置与尺寸已恢复"; finish(); return
                }
                if !triedAgain && now-began >= 0.5 {
                    triedAgain = true
                    if (mode != .payment || p.window.currentPaymentHost()) && p.window.stillOverlaps(p.original, dot:p.dot) {
                        let before = ProcessInfo.processInfo.systemUptime
                        change(p,from:r,to:p.desired,restoring:false)
                        lastWriteDeadline = now + 0.85 + (ProcessInfo.processInfo.systemUptime-before)
                    }
                } else if now-began > 1.1 {
                    action = "Safari 未接受调整"
                    note = "可在打开 Apple Pay 前点击“提前避让”。"
                }
                return
            }
            observedChange = true
            action = "\(dims(p.original)) → \(dims(r))"
            if nearly(r,p.desired) && !r.intersects(p.dot) {
                owned = [p.original,r]
                note = "已按 Dot 的位置给 Safari 留出空间。"
            } else if now-began > 1.1 {
                note = "未能按计划调整，正在还原。"
                release(now)
            }
        }
    }

    func release(_ now:Double) {
        guard let p = plan else { finish(); return }
        if mode == .retry { attempts = 0 }
        mode = .closing
        let state = p.window.read()
        if case .gone = state { lost(); return }
        if case .ready(let r) = state {
            if nearly(r,p.original) {
                if !observedChange && now < lastWriteDeadline && attempts == 0 {
                    nextCheck = lastWriteDeadline; return
                }
                if observedChange || attempts > 0 {
                    restore = "已确认恢复原大小和位置"
                } else {
                    action = "未观察到窗口调整"
                    restore = "窗口仍在原位"
                }
                finish(); return
            }
            guard ours(r) else { userChanged(); return }
            observedChange = true
            if attempts < 6 { change(p,from:r,to:p.original,restoring:true) }
        }
        if attempts >= 6 {
            mode = .retry
            restore = "未能确认恢复"
            note = "请让原窗口可见，再点“立即恢复”。"
            return
        }
        nextCheck = now + [0.22,0.38,0.6,0.9,1.4,2][attempts]
        attempts += 1
        restore = "正在核对原位置和尺寸"
    }
    private func userChanged() {
        restore = "窗口已另行调整，保留新布局"
        note = "检测到其他位置或尺寸，已停止写入。"
        finish()
    }
    private func lost() {
        restore = "原窗口已关闭"
        note = "未操作其他窗口。"
        finish()
    }
    private func finish() {
        mode = .idle
        owned.removeAll()
        plan = nil
        wrote = false
        noHostUntil = -.infinity
        expires = .infinity
        nextCheck = .infinity
    }
}
