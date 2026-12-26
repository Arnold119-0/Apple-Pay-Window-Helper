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
    private var returnWrite:Double?
    private var lastOffset:CGPoint?
    private var correctionSent=false
    private var settlingSince:Double?
    private var verifiedReads=0
    private var recoveringLaunch=false
    private var watchedDrag=false
    private var writes=0
    private var armedRetry=false
    private var resolutionLimit=0.0
    private static let offsets:[Double]=[0.14,0.18,0.24,0.30,0.42,0.62,0.86,1.2]
    private static let stableTime=0.60
    private static let drift:CGFloat=64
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
        writeUntil=0
        captureUntil = now + Self.captureLimit
        holdingUntil = now + (preview ? 4 : 600)
        returnAt = .infinity
        autoRetries = 0
        moved = false
        sent = false
        sawDrag = false
        homeSeen = nil
        recoveringLaunch=false
        watchedDrag=false
        armedRetry=false
        returnWrite=nil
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
        sourceNote = note + " · 原点 " + coordinate(p.home)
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
        let result = panel.move(p, from:p.home, returning:false,correction:.zero)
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
            guard store.save(p), p.fits(r), abs(p.corner.minX-r.minX)<=3,
                  abs(p.corner.minY-r.minY)<=Self.drift else {
                movement = "系统限制了位置，正在撤回"
                beginReturn(now); return
            }
            showLanding(p,r)
            phase = .parked
            if preview { holdingUntil = now+(armed ? 60 : 3) }
            nextCheck = now + 0.25
            if now >= returnAt { beginReturn(now) }
        }
    }
    private func coordinate(_ r:CGRect)->String {
        "(\(Int(r.minX.rounded())), \(Int(r.minY.rounded())))"
    }
    private func showLanding(_ p:MovePlan,_ r:CGRect) {
        let pos=p.petAt(r)
        movement = "Dot 预计在 " + coordinate(pos) + " · 透明窗右缘 " + String(Int(ceil(r.maxX)))
    }
    // Only the measured landing is replaceable. Never promote a transient
    // corner, clamped frame, or in-flight frame to become the next home.
    private func track(_ r:CGRect, for p:MovePlan)->MovePlan {
        var updated=p
        updated.landed=r
        plan=updated
        if !store.save(updated) { sourceNote="恢复记录未更新，仍在内存中保留原位" }
        return updated
    }
    func tick(_ now: Double) {
        switch phase {
        case .idle,.retry: return
        case .locating:
            if now >= captureUntil { fail(generation,"定位超时，请用鼠标重新定位",now:now) }
        case .outbound:
            if now >= nextCheck || now >= writeUntil { inspectArrival(now) }
        case .parked:
            if panel.dragging, let p=plan, case .frame(let r)=panel.observe(p.key),
               !nearly(r,p.parked,tolerance:1) { watchedDrag=true }
            if now >= min(holdingUntil,returnAt) { beginReturn(now); return }
            guard now >= nextCheck, let p=plan else { return }
            nextCheck = now+0.30
            switch panel.observe(p.key) {
            case .gone: retired(now)
            case .unavailable: break
            case .frame(let r):
                if nearly(r,p.parked,tolerance:1) { watchedDrag=false;return }
                if !p.atCorner && nearly(r,p.home,tolerance:1) { beginReturn(now);return }
                guard sameSize(r.size,p.home.size), !watchedDrag else { changed(now);return }
                // The pet's host can shift vertically as it animates. Keep
                // the true frame for Safari without changing the saved start.
                if abs(r.minY-p.corner.minY)<=Self.drift && abs(r.minX-p.corner.minX)<=3 && p.fits(r) {
                    let adjusted=track(r,for:p)
                    moved=true
                    showLanding(adjusted,r)
                } else if nearly(r,p.corner,tolerance:Self.drift) {
                    _=track(r,for:p)
                    moved=true
                    beginReturn(now)
                } else { changed(now) }
            }
        case .restoring:
            if now >= nextCheck { restore(now) }
        }
    }
    // One slow retry when the original panel becomes accessible. A parked
    // panel that keeps refusing returns must not start an infinite write loop.
    func checkRetry(_ now: Double) {
        guard phase == .retry, let p=plan else { return }
        switch panel.observe(p.key) {
        case .gone: retired(now)
        case .unavailable: break
        case .frame(let r):
            if nearly(r,p.home,tolerance:1) || (autoRetries<1 && !panel.dragging && !armedRetry) {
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
    // An explicit click can retry a rejected position after an animation.
    // It cannot redirect a return to another process, panel, or display.
    func retryOriginal(_ now:Double) {
        if phase == .retry, let p=plan, case .frame(let r)=panel.observe(p.key),
           sameSize(r.size,p.home.size), !panel.dragging, !nearly(r,p.home,tolerance:1) {
            _=track(r,for:p)
            watchedDrag=false
            recoveringLaunch=false
            armedRetry=false
            autoRetries=0
        }
        release(now)
    }
    func keepCurrent(_ now:Double) {
        if phase == .retry { pendingStarts.removeAll();changed(now) }
    }
    func recover(_ p: MovePlan, now: Double) {
        guard !busy else { return }
        plan=p
        sourceNote = "正在核对上次原点 " + coordinate(p.home)
        movement = "重新核对同一悬浮窗"
        moved = true
        recoveringLaunch=true
        beginReturn(now)
    }
    private func beginReturn(_ now: Double) {
        phase = .restoring
        attempts = 0
        writes=0
        returnWrite=nil
        settlingSince=nil
        lastOffset=nil
        correctionSent=false
        homeSeen = nil
        verifiedReads=0
        resolutionLimit=now+8.0
        payments.removeAll()
        recovery = "正在移回原位"
        restore(now)
    }
    private func waitForRetry(_ r:CGRect?) {
        phase = .retry
        armedRetry = r != nil
        let delta=r.map { " · 当前 " + coordinate($0) } ?? ""
        recovery = "未确认，请点「立即恢复」" + delta
    }
    private func restore(_ now: Double) {
        guard var p=plan else { finish("无待恢复位置",now); return }
        let state = panel.observe(p.key)
        if case .gone = state { retired(now); return }
        if case .frame(let r) = state, nearly(r,p.home,tolerance:1) {
            if !moved && now < writeUntil { nextCheck = writeUntil; return }
            if homeSeen==nil { homeSeen=now }
            verifiedReads+=1
            if let first=homeSeen, now-first>=Self.stableTime, verifiedReads>=3 {
                finish("已确认回位 " + coordinate(r),now)
            } else { nextCheck=now+0.12 }
            return
        }
        homeSeen=nil
        verifiedReads=0
        if attempts>=Self.offsets.count || now>=resolutionLimit {
            if case .frame(let r)=state { waitForRetry(r) } else { waitForRetry(nil) }
            return
        }
        if case .frame(let r) = state {
            guard sameSize(r.size,p.home.size) else { changed(now);return }
            let stillAtLanding=nearly(r,p.parked,tolerance:1)
            if panel.dragging {
                if !stillAtLanding { changed(now);return }
                nextCheck=now+0.13;return
            }
            if !stillAtLanding {
                if recoveringLaunch && writes==0 { waitForRetry(r);return }
                if watchedDrag { changed(now);return }
                let nearCorner=nearly(r,p.corner,tolerance:Self.drift)
                let nearHome=nearly(r,p.home,tolerance:Self.drift)
                let recentlyWritten=returnWrite.map{ now-$0<=2.0 } ?? false
                // Don't issue a new move in the middle of a compositor
                // animation. Wait until it settles or we reach the limit.
                if recentlyWritten && !nearHome && !nearCorner {
                    if settlingSince==nil { settlingSince=now }
                    if now-(settlingSince ?? now)<0.65 { nextCheck=now+0.12;return }
                    waitForRetry(r);return
                }
                guard nearCorner || (nearHome && !recoveringLaunch) || (recentlyWritten && nearHome) else {
                    if writes>0 { waitForRetry(r) } else { changed(now) }
                    return
                }
                p=track(r,for:p)
            }
            settlingSince=nil
            // Most hosts need only the original coordinates. If two separate
            // writes settle at the same small offset, try its inverse once.
            var correction=CGPoint.zero
            let offset=CGPoint(x:p.home.minX-r.minX,y:p.home.minY-r.minY)
            let bounded=abs(offset.x)<=40 && abs(offset.y)<=40
            if writes>=2 && bounded && !correctionSent && offset == lastOffset &&
               p.returnTarget(offset) != nil {
                correction=offset
            }
            let result=panel.move(p,from:r,returning:true,correction:correction)
            if result != .refused {
                if correction != .zero { correctionSent=true }
                lastOffset=(writes>0 && bounded) ? offset : nil
                returnWrite=now
                writes+=1
                watchedDrag=false
            }
            recovery = "核对原位 " + coordinate(p.home) + " · 第 " + String(attempts+1) + " 次"
        }
        nextCheck=now+Self.offsets[attempts]
        attempts+=1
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
