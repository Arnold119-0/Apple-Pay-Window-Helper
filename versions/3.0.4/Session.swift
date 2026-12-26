import CoreGraphics
import Foundation

enum WindowState {
    case ready(CGRect), unavailable, gone
}

protocol BrowserWindow: AnyObject {
    // Bound once, never resolve a new main window on return.
    var dragging: Bool { get }
    var stagedWrites: Bool { get }
    func read() -> WindowState
    func currentPaymentHost() -> Bool
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool
    func setSize(_ size: CGSize) -> Bool
    func setOrigin(_ point: CGPoint) -> Bool
}
extension BrowserWindow {
    var dragging: Bool { false }
    var stagedWrites: Bool { false }
}
func dims(_ r:CGRect) -> String { "\(Int(r.width.rounded())) × \(Int(r.height.rounded()))" }
struct Plan {
    let window: BrowserWindow
    let original: CGRect
    let desired: CGRect
    let dot: CGRect
}
enum Choice { case skip(String), retryHost(String), use(Plan) }

// This object owns exactly one resize. Partial writes may be undone; user
// changes, closed windows and replacement windows must never be overwritten.
final class Session {
    enum Mode { case idle, preview, armed, payment, closing, retry }
    private(set) var mode = Mode.idle
    private(set) var action = "尚未调整"
    private(set) var occlusion = "尚未检测"
    private(set) var restore = "无待恢复窗口"
    private(set) var note = "等待 Dot 到达左上角。"
    private var plan: Plan?
    private var owned = [CGRect]()
    private var expires = Double.infinity
    private var nextCheck = Double.infinity
    private var attempts = 0
    private var began = 0.0
    private var observedChange = false
    private var wrote = false
    private var triedAgain = false
    private var continuationCount = 0
    private var stageUntil = -Double.infinity
    private var restoringUntil = -Double.infinity
    private var lastWriteDeadline = -Double.infinity
    private var acceptCorrectionUntil = -Double.infinity
    private var hostRetryDeadline = -Double.infinity
    private var rechecking = false
    private var paymentSource = 0
    private var successSeen = false
    private var maybeArmedSource: Int?
    private var armedCheckUntil = -Double.infinity
    private var restoreCorrectionUntil = -Double.infinity
    private var possibleDismissal: Double?
    private var dismissedAt: Double?
    private var automaticRetryUsed = false
    private var manualMoveSeen = false
    private var noHostUntil = -Double.infinity
    let choose: (Bool) -> Choice
    init(choose: @escaping (Bool) -> Choice) { self.choose = choose }
    var busy:Bool { mode != .idle }
    var sameHost:Bool { plan?.window.currentPaymentHost() == true }
    var needsRestore:Bool { plan != nil && wrote }
    var timerNeeded:Bool { busy && mode != .retry }
    func remaining(_ time:Double) -> Int { expires.isFinite ? max(0,Int(ceil(expires - time))) : 0 }

    func start(_ kind:Mode, now:Double) {
        guard !busy, kind == .preview || kind == .armed || kind == .payment else { return }
        mode = kind
        began = now
        maybeArmedSource = nil
        restoreCorrectionUntil = -.infinity
        possibleDismissal = nil
        dismissedAt = nil
        manualMoveSeen = false
        automaticRetryUsed = false
        lastWriteDeadline = now+0.85
        acceptCorrectionUntil = -Double.infinity
        if !rechecking { hostRetryDeadline = now + 1.55 }
        expires = now + (kind == .armed ? 60 : (kind == .preview ? 3.2 : 600))
        nextCheck = now + 0.20
        action = "未调整"
        occlusion = kind == .payment ? "检测中" : (kind == .armed ? "等待 Apple Pay" : "仅试运行")
        restore = "无需恢复"
        successSeen = false
        observedChange = false
        triedAgain = false
        continuationCount = 0
        stageUntil = -.infinity
        restoringUntil = -.infinity
        attempts = 0
        owned.removeAll()
        noHostUntil = -.infinity
        let pick = choose(kind == .payment)
        switch pick {
        case .skip(let why), .retryHost(let why):
            note = why
            if kind != .payment { finish() }
            else {
                noHostUntil = now + 8
                if case .skip = pick {
                    hostRetryDeadline = -.infinity
                }
            }
        case .use(let p):
            guard case .ready(let current) = p.window.read(), nearly(current,p.original), !p.window.dragging,
                  kind != .payment || p.window.currentPaymentHost() else {
                note = "Safari 已切换或暂时不可调整"
                if kind == .payment && now < hostRetryDeadline { noHostUntil = now + 1.65 }
                else { finish() }
                return
            }
            plan = p
            wrote = true
            owned = [p.original]
            action = "计划 \(dims(p.original)) → \(dims(p.desired))"
            if p.window.stagedWrites && kind == .payment { nextCheck = now + 0.10 }
            restore = "已记住原位置和尺寸"
            note = "仅调整刚才选中的 Safari 窗口"
            let before = ProcessInfo.processInfo.systemUptime
            change(p, from:current, to:p.desired, restoring:false)
            let elapsed = ProcessInfo.processInfo.systemUptime-before
            stageUntil = now + elapsed + 1.45
            lastWriteDeadline += elapsed
            acceptCorrectionUntil = now + elapsed + 0.55
        }
    }

    private func remember(_ r:CGRect) {
        if !owned.contains(where:{ nearly($0,r) }) { owned.append(r) }
    }
    private func ours(_ r:CGRect) -> Bool { owned.contains(where:{ nearly($0,r) }) }

    // Safari may align a window to the desktop when breaking a Fill layout.
    // Accept only a small, short-lived correction to a frame we just requested.
    // Once settled, keep a single exact (within 2 pt) frame as the owner.
    private func corrected(_ r:CGRect, _ expected:CGRect, _ p:Plan) -> Bool {
        guard !p.window.dragging, r.width >= 528, r.height >= 418,
              r.width <= p.original.width + 2, r.height <= p.original.height + 2 else { return false }
        return abs(r.minX - expected.minX) <= 20 && abs(r.minY - expected.minY) <= 20 &&
               abs(r.width - expected.width) <= 16 && abs(r.height - expected.height) <= 16
    }
    // A delayed Safari layout can commit one axis pair, discarding the other.
    // Match exactly the two combinations issued for this particular window.
    private func intermediate(_ r:CGRect,_ p:Plan) -> Bool {
        guard !p.window.dragging, !nearly(r,p.desired), !nearly(r,p.original) else { return false }
        let sizeOnly = CGRect(origin:p.original.origin,size:p.desired.size)
        let movedOnly = CGRect(origin:p.desired.origin,size:p.original.size)
        return nearly(r,sizeOnly) || nearly(r,movedOnly)
    }
    // Safari can detach a sheet by resetting the document's position but
    // leaving exactly our shrunken size. Only accept this at dismissal,
    // and only if it was our verified window and no drag was observed.
    private func sheetReset(_ r:CGRect,_ p:Plan) -> Bool {
        p.window.stagedWrites && observedChange && !manualMoveSeen && !p.window.dragging &&
        !nearly(r,p.original) && !nearly(r,p.desired) &&
        nearly(r,CGRect(origin:p.original.origin,size:p.desired.size))
    }
    private func ownsOrSettling(_ r:CGRect, _ p:Plan, _ now:Double) -> Bool {
        if ours(r) { return true }
        if mode == .closing, let end = dismissedAt, now - end <= 3.0,
           sheetReset(r,p), possibleDismissal.map({end - $0 <= 0.85}) ?? true {
            remember(r)
            return true
        }
        if ((!observedChange && now <= stageUntil) || (mode == .closing && now <= restoringUntil)),
           intermediate(r,p) {
            remember(r)
            return true
        }
        if mode == .closing && now <= restoreCorrectionUntil && corrected(r,p.original,p) {
            remember(r); return true
        }
        guard now <= acceptCorrectionUntil, !observedChange, !p.window.dragging else { return false }
        if corrected(r,p.desired,p) || owned.dropFirst().contains(where:{corrected(r,$0,p)}) {
            remember(r)
            return true
        }
        return false
    }

    // Shrink first. On the return trip move the small window first, so an
    // expansion can't push it off screen. Read back after each individual AX call.
    private func change(_ p:Plan, from old:CGRect, to target:CGRect, restoring:Bool) {
        var current = old
        for sizing in [!restoring, restoring] {
            var expected = current
            if sizing { expected.size = target.size } else { expected.origin = target.origin }
            if nearly(current,expected) { continue }
            guard case .ready(let live) = p.window.read(), nearly(live,current), !p.window.dragging else { return }
            let ok = sizing ? p.window.setSize(target.size) : p.window.setOrigin(target.origin)
            if ok { remember(expected) }
            if p.window.stagedWrites {
                // A second AX write in this same run-loop turn can replace the
                // first one on Safari. Verify and continue on the next tick.
                if ok && !nearly(expected,target) && !restoring {
                    note = "正在分步调整 Safari，等待窗口稳定。"
                }
                return
            }
            guard case .ready(let r) = p.window.read() else { return }
            if !nearly(r,expected) && !nearly(r,current) {
                guard !p.window.dragging else { return }
                let sizeApplied = ok && sizing && abs(r.width - expected.width) <= 2 && abs(r.height - expected.height) <= 2 &&
                    abs(r.minX - expected.minX) <= max(24,abs(current.width - expected.width)+2) &&
                    abs(r.minY - expected.minY) <= max(24,abs(current.height - expected.height)+2)
                let clamped = ok && sizing && abs(r.minX-current.minX)<=2 && abs(r.minY-current.minY)<=2 &&
                    r.width <= p.original.width+2 && r.height <= p.original.height+2
                if corrected(r,expected,p) || sizeApplied || clamped {
                    remember(r)
                    current = r
                    continue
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
            guard let p = plan, p.window.currentPaymentHost() else {
                if mode == .armed {
                    maybeArmedSource = source
                    armedCheckUntil = now + 1.55
                }
                return
            }
            maybeArmedSource = nil
            // Keep the very first frame across consecutive sheets.
            paymentSource = source
            mode = .payment
            possibleDismissal = nil
            dismissedAt = nil
            manualMoveSeen = false
            expires = now + 600
            nextCheck = now + 0.16
            attempts = 0
            successSeen = false
            occlusion = "检测中"
            return
        }
        if mode == .armed && source == maybeArmedSource && (e == .success || e == .cancel || e == .stop) {
            maybeArmedSource = nil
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
            dismissedAt = now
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
            else if mode == .payment && now >= nextCheck && now <= hostRetryDeadline {
                let prior = occlusion
                finish()
                rechecking = true
                start(.payment,now:now)
                rechecking = false
                occlusion = prior
            }
            return
        }
        guard now >= nextCheck else { return }
        if mode == .closing { release(now); return }
        guard let p = plan else { return }
        nextCheck = now + 0.28
        if mode == .armed, let source = maybeArmedSource, now <= armedCheckUntil, p.window.currentPaymentHost() {
            event(.start,now:now,source:source)
        }
        switch p.window.read() {
        case .unavailable: return
        case .gone: lost()
        case .ready(let r):
            if p.window.dragging && !ours(r) { manualMoveSeen = true }
            if mode == .payment && !ours(r) && sheetReset(r,p) {
                if possibleDismissal == nil { possibleDismissal = now }
                if now - (possibleDismissal ?? now) < 0.85 {
                    nextCheck = now + 0.14
                    return
                }
            } else { possibleDismissal = nil }
            guard ownsOrSettling(r,p,now) else {
                if !observedChange && !p.window.dragging && now < acceptCorrectionUntil {
                    nextCheck = acceptCorrectionUntil
                    return
                }
                userChanged(r,p); return
            }
            if nearly(r,p.original) {
                if observedChange {
                    restore = "原位置与尺寸已恢复"; finish(); return
                }
                if !triedAgain && now-began >= 0.5 {
                    triedAgain = true
                    if (mode != .payment || p.window.currentPaymentHost()) && p.window.stillOverlaps(p.original, dot:p.dot) {
                        let before = ProcessInfo.processInfo.systemUptime
                        change(p,from:r,to:p.desired,restoring:false)
                        let elapsed = ProcessInfo.processInfo.systemUptime-before
                        stageUntil = now + 1.45 + elapsed
                        lastWriteDeadline = now + 0.85 + elapsed
                        acceptCorrectionUntil = now + 0.55 + elapsed
                    }
                } else if now-began > 1.1 {
                    action = "Safari 未接受调整"
                    note = "可在打开 Apple Pay 前点击“提前避让”。"
                }
                return
            }
            let adjustedSize = p.window.stagedWrites && !observedChange && !nearly(r,p.desired) &&
                abs(r.width-p.desired.width) <= 2 && abs(r.height-p.desired.height) <= 2 &&
                corrected(r,CGRect(origin:p.original.origin,size:p.desired.size),p)
            if p.window.dragging && !observedChange && !nearly(r,p.desired) {
                nextCheck = now + 0.16
                return
            }
            if !observedChange && (intermediate(r,p) || adjustedSize) && now <= stageUntil &&
                continuationCount < (p.window.stagedWrites ? 3 : 1) &&
                (p.window.stagedWrites || nearly(CGRect(origin:r.origin,size:p.desired.size),p.desired)) {
                // Recheck the original host between sizing and moving. A
                // dismissal or focus change can precede the cancel event.
                guard (mode != .payment || p.window.currentPaymentHost()),
                      p.window.stillOverlaps(p.original,dot:p.dot) else { release(now); return }
                continuationCount += 1
                let before = ProcessInfo.processInfo.systemUptime
                change(p,from:r,to:p.desired,restoring:false)
                let elapsed = ProcessInfo.processInfo.systemUptime - before
                acceptCorrectionUntil = now + 0.55 + elapsed
                lastWriteDeadline = now + 0.85 + elapsed
                nextCheck = now + 0.22
                return
            }
            observedChange = true
            action = "\(dims(p.original)) → \(dims(r)) · 左缘 \(Int(r.minX.rounded()))"
            if r.intersection(p.dot).isEmpty && !intermediate(r,p) {
                owned = [p.original,r]
                note = occlusion == "系统报告有遮挡" ?
                    "已避开 Dot。如未显示触控 ID，请取消后用“提前避让”再试。" :
                    "已按 Dot 的位置给 Safari 留出空间。"
            } else if now-began > 1.1 {
                note = "未能按计划调整，正在还原。"
                release(now)
            }
        }
    }

    // A window may have been minimized longer than the initial retry
    // budget. Recheck from the slow watcher while retaining the same AX
    // handle. Never move a replacement window or fight a manual change.
    func checkRetry(_ now:Double) {
        guard mode == .retry, let p=plan else { return }
        switch p.window.read() {
        case .gone: lost()
        case .unavailable: return
        case .ready(let frame):
            guard !p.window.dragging else { return }
            if nearly(frame,p.original) {
                restore = "已确认恢复原大小和位置"
                finish()
            } else if !ours(frame) { userChanged(frame,p) }
            else if !automaticRetryUsed {
                automaticRetryUsed = true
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
            guard ownsOrSettling(r,p,now) else {
                if !observedChange && !p.window.dragging && now < acceptCorrectionUntil {
                    nextCheck = acceptCorrectionUntil
                    return
                }
                userChanged(r,p); return
            }
            observedChange = true
            if attempts < 6 && !p.window.dragging {
                let before = ProcessInfo.processInfo.systemUptime
                change(p,from:r,to:p.original,restoring:true)
                restoringUntil = now + 0.55 + (ProcessInfo.processInfo.systemUptime - before)
                if case .ready(let updated) = p.window.read(), nearly(updated,p.original) {
                    restoreCorrectionUntil = now + 0.48 + (ProcessInfo.processInfo.systemUptime - before)
                }
            }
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
    private func userChanged(_ r:CGRect,_ p:Plan) {
        restore = "窗口已另行调整，保留新布局"
        func frame(_ v:CGRect)->String { "\(Int(v.minX)),\(Int(v.minY)) · \(dims(v))" }
        note = "原位置 \(frame(p.original))，计划 \(frame(p.desired))，实际 \(frame(r))。"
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
