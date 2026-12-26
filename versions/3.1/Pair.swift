import Foundation

enum SideLayout {
    // Use the window server's measured, landed panel, including transparent
    // space. A panel can be larger than the display and have a negative origin.
    static func exclusion(panel:CGRect,screen:CGRect,scale:CGFloat) -> CGRect? {
        guard scale.isFinite, scale>0, panel.width>0, panel.height>0,
              screen.width>0, screen.height>0, !panel.isInfinite, !screen.isInfinite,
              [panel.minX,panel.minY,panel.maxX,panel.maxY,screen.minX,
               screen.minY,screen.maxX,screen.maxY].allSatisfy({$0.isFinite}) else { return nil }
        let visible=panel.intersection(screen)
        guard !visible.isNull, !visible.isEmpty else { return nil }
        let edge = ceil(visible.maxX + 20.0/scale)
        guard edge.isFinite, edge>screen.minX else { return nil }
        return CGRect(x:screen.minX,y:screen.minY,width:edge-screen.minX,height:screen.height)
    }
    static func frame(original r:CGRect, screen:CGRect, avoiding band:CGRect) -> CGRect? {
        guard screen.insetBy(dx:-8,dy:-8).contains(r), r.width>=530, r.height>=420,
              r.minX < band.maxX, r.intersects(band), band.minX==screen.minX else { return nil }
        // Preserve height and right edge. On a small window, use free space
        // on the right before violating the minimum width. Never enlarge.
        let left = ceil(band.maxX)
        let right = min(screen.maxX,max(left+530,r.maxX))
        let width = floor(min(r.width,right-left))
        guard width>=530 else { return nil }
        return CGRect(x:left,y:r.minY,width:width,height:r.height)
    }
}

/// Coordinates the two independently verified returns. Safari is only
/// touched after the pinned window reaches its expected position. A missed
/// Safari request must never prevent the pet's own return or vice versa.
final class Pair {
    typealias Choose = (MovePlan, Bool) -> Choice
    let dot:Journey
    let choose:Choose
    private var browser:Session?
    private var generation = -1
    private var next=0.0
    private var deadline=0.0
    private var started=false
    private var auto=false
    private var closing=false
    private var pending=""
    private var recheckThrough=0.0
    private var nextRecheck=0.0
    private var lostHostAt:Double?
    init(_ journey: Journey, choose: @escaping Choose) {
        self.dot=journey
        self.choose=choose
    }
    var busy:Bool { dot.busy || browser?.busy == true }
    var timerNeeded:Bool { dot.timerNeeded || browser?.timerNeeded == true }
    var needsRetry:Bool { dot.phase == .retry || browser?.mode == .retry }
    var resizing:Bool { browser?.busy == true }
    var safariStatus:String {
        guard let s=browser else { return pending.isEmpty ? "尚未调整" : pending }
        if !s.needsRestore && s.action == "未调整" { return s.note }
        return s.action
    }
    var safariRecovery:String { browser?.restore ?? "无需恢复" }
    func event(_ event: PayEvent, id:Int, now:Double) {
        dot.event(event,id:id,now:now)
        guard let b=browser, b.busy else { return }
        switch event {
        case .start:
            guard dot.phase == .parked, !dot.returningSoon else { return }
            recheckThrough=now+2.0
            nextRecheck=now+0.12
            lostHostAt=nil
            if !auto || closing {
                b.event(.start,now:now)
                if b.mode == .closing {
                    // Another sheet is still attaching or belongs to another
                    // window. Complete the old return, then select afresh.
                    started=false; next=0; deadline=0
                }
                auto=true;closing=false
            }
        case .cancel,.success,.stop:
            // Journey resolves overlaps and filters other source IDs.
            if dot.returningSoon && !closing {
                closing=true
                recheckThrough=0
                if b.mode == .payment { b.event(event,now:now) }
                else { b.release(now) }
            }
        case .blocked,.clear:
            if auto && !closing { b.event(event,now:now) }
        }
    }
    func checkRetry(_ now:Double) {
        dot.checkRetry(now)
        browser?.checkRetry(now)
    }
    func release(_ now:Double, requested:Bool=false) {
        if requested { dot.retryOriginal(now) } else { dot.release(now) }
        if let b=browser,b.busy { b.release(now) }
        started=true
    }
    func tick(_ now:Double) {
        dot.tick(now)
        if let b=browser, b.busy {
            // A new sheet can arrive while the old one is still animating
            // away. Never carry a stale host over to another document.
            if !closing, auto, b.mode == .payment, now<=recheckThrough, now>=nextRecheck {
                nextRecheck=now+0.16
                if b.sameHost { lostHostAt=nil }
                else if let t=lostHostAt, now-t>=0.14 {
                    b.release(now)
                    started=false; deadline=0; next=0; recheckThrough=0
                } else { lostHostAt=now }
            }
            if b.mode != .retry && b.mode != .closing &&
                (dot.generation != generation || dot.phase != .parked) {
                b.release(now)
            } else { b.tick(now) }
            if b.busy { return }
        }
        if generation != dot.generation {
            generation=dot.generation
            browser=nil
            pending="等待 Dot 到位"
            started=false; closing=false; auto=false
            deadline=0; next=0; recheckThrough=0; lostHostAt=nil
        }
        guard !started, dot.phase == .parked, !dot.returningSoon,
              let move=dot.plan else {
            if !started && !dot.busy { pending="未调整" }
            return
        }
        if deadline==0 { deadline=now+3.5 }
        guard now>=next else { return }
        browser=nil
        let automatic = !dot.preview
        let pick=choose(move,automatic)
        switch pick {
        case .retryHost(let reason):
            pending=reason
            next=now+0.19
            if now>=deadline { started=true }
        case .skip(let reason):
            started=true;pending=reason
        case .use(let plan):
            let session=Session { _ in .use(plan) }
            browser=session
            auto=automatic
            started=true
            if automatic { session.event(.start,now:now) }
            else { session.start(dot.armed ? .armed : .preview,now:now) }
        }
    }
}
