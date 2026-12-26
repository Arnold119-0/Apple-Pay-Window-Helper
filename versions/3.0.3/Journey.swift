import Foundation

/// One serialized payment lifecycle. A capture completion must hold the
/// matching generation and is valid only while this request is still live.
final class Journey {
    enum Phase { case idle, locating, outbound, parked, restoring, retry }
    static let captureLimit = 2.5
    private(set) var phase = Phase.idle
    private(set) var movement = "等待 Apple Pay"
    private(set) var recovery = "没有待恢复的位置"
    private(set) var occlusion = "尚未检测"
    private(set) var sourceNote = "仅操作你定位的 Dot"
    private(set) var plan: MovePlan?
    private(set) var preview = false
    private(set) var armed = false
    private(set) var generation = 0
    private var payments = Set<Int>()
    private var pendingStarts = Set<Int>()
    private var captureUntil = 0.0
    private var writeUntil = 0.0
    private var holdingUntil = Double.infinity
    private var returnAt = Double.infinity
    private var nextCheck = 0.0
    private var attempts = 0
    private var autoRetries = 0
    private var moved = false
    private var sawDrag = false
    private var sent = false
    private var homeSeen: Double?
    private let panel: PanelControl
    private let store: RecoveryStore

    init(_ panel: PanelControl, _ store: RecoveryStore) {
        self.panel = panel
        self.store = store
    }
    var busy: Bool { phase != .idle }
    var timerNeeded: Bool { busy && phase != .retry }
    var needsReturn: Bool { plan != nil }
    var needsLookup: Bool { phase == .locating && !sent }
    var returningSoon: Bool { returnAt.isFinite }
    func valid(_ ticket: Int, _ now: Double) -> Bool {
        phase == .locating && generation == ticket && now < captureUntil
    }
    func takeTicket() -> Int? {
        guard needsLookup else { return nil }
        sent = true
        return generation
    }
    private func begin(_ now: Double, preview: Bool) {
        generation += 1
        phase = .locating
        armed=false
        self.preview = preview
        captureUntil = now + Self.captureLimit
        holdingUntil = now + (preview ? 4 : 600)
        returnAt = .infinity
        autoRetries = 0
        moved = false
        sent = false
        sawDrag = false
        homeSeen = nil
        movement = "正在确认 Dot 位置"
        recovery = "尚未移动"
        occlusion = preview ? "仅试运行" : "等待系统反馈"
        sourceNote = "正在核对已定位的悬浮窗"
    }
    func tryPreview(now: Double, arm:Bool=false) {
        if !busy { begin(now, preview:true); armed=arm }
    }
    func event(_ event: PayEvent, id: Int, now: Double) {
        if event == .start {
            if phase == .retry { return }
            if phase == .restoring { pendingStarts.insert(id); return }
            payments.insert(id)
            if !busy { begin(now,preview:false) }
            if preview || returningSoon { occlusion = "等待系统反馈" }
            preview = false; armed=false
            holdingUntil = now+600
            returnAt = .infinity
            if plan != nil { recovery = "已记住原位置" }
            return
        }
        if phase == .restoring {
            if event == .cancel || event == .success || event == .stop { pendingStarts.remove(id) }
            return
        }
        guard payments.contains(id), busy, !preview else { return }
        switch event {
        case .clear, .blocked:
            occlusion = event == .clear ? "系统报告无遮挡" : "系统报告有遮挡"
        case .success, .cancel, .stop:
            payments.remove(id)
            guard payments.isEmpty else { return }
            if phase == .locating {
                movement = "付款面板已关闭，未移动 Dot"
                finish("无需恢复", now)
            } else {
                returnAt = now + (event == .success ? 1.25 : 0.4)
                recovery = "等待 Apple Pay 关闭"
            }
        case .start: break
        }
    }
    func fail(_ ticket: Int, _ reason: String, now: Double) {
        guard generation == ticket && phase == .locating else { return }
        movement = reason
        sourceNote = "请确认 Dot 可见，必要时点「重新定位」"
        finish("无需恢复",now)
    }
    func accept(_ ticket: Int, plan p: MovePlan, note: String, now: Double) {
        guard valid(ticket,now) else { return }
        guard !panel.dragging, case .frame(let r) = panel.observe(p.key),
              nearly(r,p.home,tolerance:1) else {
            fail(ticket,"悬浮窗已变化或正在拖动，本次跳过",now:now); return
        }
        sourceNote = note
        if p.atCorner {
            plan=p
            phase = .parked
            movement = "Dot 已在左上角"
            recovery = "无需移回 Dot"
            if preview { holdingUntil = now+(armed ? 60 : 3) }
            nextCheck = now+0.25
            return
        }
        guard store.save(p) else {
            fail(ticket,"无法保存原位置，已取消移动",now:now); return
        }
        plan = p
        phase = .outbound
        recovery = "已记住原位置"
        let start = ProcessInfo.processInfo.systemUptime
        let result = panel.move(p, from:p.home, returning:false)
        let after = now + (ProcessInfo.processInfo.systemUptime-start)
        if result == .refused {
            movement = "悬浮窗拒绝移动，请检查定位"
            finish("未发送移位请求",now)
            return
        }
        writeUntil = after + (result == .uncertain ? 6 : 1.35)
        nextCheck = after + 0.08
        movement = result == .submitted ? "正在移到左上角" : "移动请求未确认，正在复查原位"
    }
    private func inspectArrival(_ now: Double) {
        guard var p = plan else { finish("无待恢复位置",now); return }
        nextCheck = now + 0.10
        if panel.dragging { sawDrag = true }
        switch panel.observe(p.key) {
        case .gone: retired(now)
        case .unavailable:
            if now >= writeUntil { beginReturn(now) }
        case .frame(let r):
            if nearly(r,p.home) {
                if now >= writeUntil {
                    movement = "未检测到移位，请检查辅助功能和定位"
                    finish("Dot 仍在原位",now)
                }
                return
            }
            if !sameSize(r.size,p.home.size) { changed(now); return }
            if !nearly(p.corner,r,tolerance:3) && (sawDrag || panel.dragging) { changed(now); return }
            // Some window managers clamp the origin. Record only the immediate
            // result on the *same* panel, so that even a failed trip can return.
            p.landed = r
            plan = p
            moved = true
            guard store.save(p), p.fits(r), nearly(p.corner,r,tolerance:3) else {
                movement = "系统限制了位置，正在撤回"
                beginReturn(now); return
            }
            let pos = p.petAt(r)
            movement = "悬浮窗已移位 · Dot 预计在 (\(Int(pos.minX.rounded())), \(Int(pos.minY.rounded())))"
            phase = .parked
            if preview { holdingUntil = now+(armed ? 60 : 3) }
            nextCheck = now + 0.25
            if now >= returnAt { beginReturn(now) }
        }
    }
    func tick(_ now: Double) {
        switch phase {
        case .idle,.retry: return
        case .locating:
            if now >= captureUntil { fail(generation,"定位超时，请用鼠标重新定位",now:now) }
        case .outbound:
            if now >= nextCheck || now >= writeUntil { inspectArrival(now) }
        case .parked:
            if now >= min(holdingUntil,returnAt) { beginReturn(now); return }
            guard now >= nextCheck, let p=plan else { return }
            nextCheck = now+0.30
            switch panel.observe(p.key) {
            case .gone: retired(now)
            case .unavailable: break
            case .frame(let r):
                if !p.atCorner && nearly(r,p.home) { finish("Dot 已回到原位",now) }
                else if !nearly(r,p.parked,tolerance:3) { changed(now) }
            }
        case .restoring:
            if now >= nextCheck { restore(now) }
        }
    }
    // While waiting for manual recovery, release a stale binding if the
    // panel is actually gone. A change of Space is not a closed window.
    func checkRetry(_ now: Double) {
        guard phase == .retry, let p=plan else { return }
        switch panel.observe(p.key) {
        case .gone: retired(now)
        case .unavailable: break
        case .frame(let r):
            if !nearly(r,p.parked,tolerance:3) || autoRetries < 1 {
                autoRetries += 1
                beginReturn(now)
            }
        }
    }
    /// Used by pause, sleep, immediate restore, quitting, and stream teardown.
    func release(_ now: Double) {
        payments.removeAll()
        pendingStarts.removeAll()
        returnAt = now
        switch phase {
        case .idle: break
        case .locating: movement = "已取消移位"; finish("无需恢复",now)
        case .outbound: inspectArrival(now)
        case .parked,.retry: beginReturn(now)
        case .restoring: break
        }
    }
    // Recover only a matching window that is still at the recorded destination.
    func recover(_ p: MovePlan, now: Double) {
        guard !busy else { return }
        plan=p
        sourceNote = "检测到上次尚未确认的原位置"
        movement = "重新核对同一悬浮窗"
        moved = true
        beginReturn(now)
    }
    private func beginReturn(_ now: Double) {
        if plan?.atCorner == true { finish("Dot 保持原位",now); return }
        phase = .restoring
        attempts = 0
        homeSeen = nil
        payments.removeAll()
        recovery = "正在移回原位"
        restore(now)
    }
    private func restore(_ now: Double) {
        guard let p=plan else { finish("无待恢复位置",now); return }
        let state = panel.observe(p.key)
        if case .gone = state { retired(now); return }
        if case .frame(let r) = state, nearly(r,p.home) {
            if !moved && now < writeUntil { nextCheck = writeUntil; return }
            if let first=homeSeen, now-first >= 0.12 {
                finish("已确认 Dot 回到原位",now)
            } else {
                if homeSeen == nil { homeSeen=now }
                nextCheck=now+0.15
            }
            return
        }
        homeSeen = nil
        if attempts >= 8 {
            phase = .retry
            recovery = "尚未回位，请点「立即恢复」"
            return
        }
        if case .frame(let r) = state {
            guard nearly(r,p.parked,tolerance:3) else { changed(now); return }
            if !panel.dragging { _ = panel.move(p,from:r,returning:true) }
        }
        nextCheck = now + [0.14,0.20,0.30,0.45,0.65,0.90,1.20,1.50][attempts]
        attempts += 1
    }
    private func retired(_ now: Double) {
        movement = "原悬浮窗已关闭"
        finish("没有操作其他窗口",now)
    }
    private func changed(_ now: Double) {
        movement = "检测到其他位置或尺寸变化"
        finish("保留新位置",now)
    }
    private func finish(_ result: String,_ now: Double) {
        if plan != nil { store.clear() }
        plan=nil
        phase = .idle
        recovery = result
        preview=false; armed=false
        payments.removeAll()
        returnAt = .infinity
        if !pendingStarts.isEmpty {
            payments = pendingStarts
            pendingStarts.removeAll()
            begin(now,preview:false)
        }
    }
}
