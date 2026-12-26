import Foundation

private let key=PanelID(owner:23,number:208,launched:Date(timeIntervalSince1970:1800000000.123))
private let display=CGRect(x:0,y:33,width:1512,height:879)
private let origin=CGRect(x:231,y:-844,width:1138,height:1867)
private let chicken=CGRect(x:763,y:57,width:74,height:67)
private let move=MovePlan.make(box:FloatBox(key:key,frame:origin),pet:chicken,screens:[display])!

private final class MemoryStore: RecoveryStore {
    var last:MovePlan?
    var fail=false
    func save(_ p:MovePlan)->Bool {
        if fail { return false }
        last=p
        return true
    }
    func clear() { last=nil }
}
private final class Mock: PanelControl {
    var dragging=false, missing=false, gone=false, refuse=false, delayed=false, clamp=false
    var frame=origin
    var writes=[CGRect]()
    var bias:CGFloat=0
    var returns=0
    var fixedOffset=false
    let store=MemoryStore()
    lazy var session=Journey(self,store)
    func observe(_ id:PanelID)->Observation {
        precondition(id == key)
        if gone { return .gone }
        return missing ? .unavailable : .frame(frame)
    }
    func move(_ plan:MovePlan, from:CGRect, returning:Bool, correction:CGPoint)->WriteResult {
        precondition(from==frame && store.last != nil && !dragging && !gone && !missing)
        let end=returning ? plan.returnTarget(correction)! : plan.corner
        precondition(returning || end==plan.corner)
        if returning { returns+=1 }
        writes.append(end)
        if refuse { return .refused }
        if !delayed {
            frame=end
            if !returning && clamp { frame.origin.x += 84 }
            if returning && (returns==1 || fixedOffset) { frame.origin.y+=bias }
        }
        return delayed ? .uncertain : .submitted
    }
    func start(preview:Bool=false,at now:Double=0) {
        if preview { session.tryPreview(now:now) } else { session.event(.start,id:7,now:now) }
        let t=session.takeTicket()!
        precondition(session.takeTicket()==nil)
        session.accept(t,plan:CornerCheck.route,note:"测试",now:now+0.01)
    }
    func parked(preview:Bool=false) {
        start(preview:preview)
        session.tick(0.15)
        precondition(session.phase == .parked && session.needsReturn && writes == [CornerCheck.expected])
    }
    func settle(_ time:Double, _ count:Int=12) {
        for k in 1...count { session.tick(time + Double(k)*0.13) }
    }
    func done(_ line:UInt=#line) {
        precondition(frame==origin && !session.busy && !session.timerNeeded && store.last==nil,"line \(line)")
    }
}

private final class MockSafari:BrowserWindow {
    var frame=display, host=true, drag=false
    var stagedWrites:Bool { true }
    var dragging:Bool { drag }
    var count=0
    func read()->WindowState { .ready(frame) }
    func currentPaymentHost()->Bool { host }
    func stillOverlaps(_ original:CGRect,dot:CGRect)->Bool { original.intersects(dot) }
    func setSize(_ size:CGSize)->Bool { count+=1;frame.size=size;return true }
    func setOrigin(_ point:CGPoint)->Bool { count+=1;frame.origin=point;return true }
}
@main private enum CornerCheck {
    static let expected=CGRect(x:-512,y:-848,width:1138,height:1867)
    static let route=move
    static func geometry() {
        precondition(move.corner == expected && move.petAt(expected).minX==20 && move.petAt(expected).minY==53)
        precondition(move.plausible(on:[display]) && !move.plausible(on:[display.offsetBy(dx:20,dy:0)]))
        precondition(move.allowsReturn(on:[CGRect(x:0,y:22,width:1512,height:945)]))
        precondition(!move.allowsReturn(on:[display.offsetBy(dx:-1512,dy:0)]))
        let manual = Anchor(point:CGPoint(x:800,y:90),panel:origin)!
        let a=manual.footprint(in:origin)!
        precondition(a.midX==800 && a.midY==90)
        precondition(manual.footprint(in:origin.offsetBy(dx:86,dy:34))==a.offsetBy(dx:86,dy:34))
        precondition(manual.footprint(in:origin.insetBy(dx:10,dy:0))==nil)
        precondition(Anchor(point:CGPoint(x:-1,y:-1),panel:origin)==nil)
        for b in [CGRect.zero,.null,.infinite,chicken.offsetBy(dx:0,dy:999),CGRect(x:100,y:36,width:400,height:400)] {
            precondition(MovePlan.make(box:FloatBox(key:key,frame:origin),pet:b,screens:[display])==nil)
        }
        let monitor=CGRect(x:-1920,y:-1036,width:1920,height:1000)
        let o=origin.offsetBy(dx:-1864,dy:-1000), p=chicken.offsetBy(dx:-1864,dy:-1000)
        let m=MovePlan.make(box:FloatBox(key:key,frame:o),pet:p,screens:[display,monitor])!
        precondition(m.petAt(m.corner).origin==CGPoint(x:-1900,y:-1016))
        let at=MovePlan.make(box:FloatBox(key:key,frame:expected),pet:move.petAt(expected),screens:[display])!
        precondition(at.atCorner)
        var random:UInt64=172382
        func draw(_ upper:Int)->CGFloat {
            random = random &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((random>>20)%UInt64(upper*2))/2
        }
        for _ in 0..<10000 {
            let d=CGRect(x:draw(7000)-3500,y:draw(4000)-2000,width:620+draw(2500),height:410+draw(1400))
            let pet=CGRect(x:d.minX+draw(Int(d.width)-181),y:d.minY+draw(Int(d.height)-181),
                           width:40+draw(140),height:40+draw(140))
            let panel=pet.insetBy(dx: -50-draw(750),dy: -50-draw(1100))
            let route=MovePlan.make(box:FloatBox(key:key,frame:panel),pet:pet,screens:[d])!
            let target=route.petAt(route.corner)
            precondition(d.contains(target) && abs(target.minX-d.minX-20)<=0.5 && abs(target.minY-d.minY-20)<=0.5)
            precondition(route.home==panel && route.home.size==route.corner.size && route.plausible(on:[d]))
        }
        print("Geometry OK · 10,000 randomized layouts, secondary displays, oversized panel and pointer offsets")
    }

    static func events() {
        for end in [PayEvent.cancel,.stop,.success] {
            let w=Mock(), s=w.session
            w.parked()
            s.event(.blocked,id:7,now:0.22)
            precondition(s.occlusion.contains("有遮挡"))
            s.event(.clear,id:7,now:0.25)
            precondition(s.occlusion.contains("无遮挡"))
            s.event(.stop,id:25,now:0.3)
            s.event(.start,id:7,now:0.4)
            s.tick(0.9)
            precondition(w.frame==expected && s.phase == .parked)
            s.event(end,id:7,now:1)
            s.event(.stop,id:7,now:1.04)
            s.tick(end == .success ? 2.23 : 1.38)
            precondition(w.frame==expected)
            s.tick(2.3);s.tick(2.6);s.tick(3);w.settle(3)
            precondition(w.writes==[expected,origin])
            w.done()
        }
        let canceled=Mock(), s=canceled.session
        s.event(.start,id:7,now:0)
        let ticket=s.takeTicket()!
        s.event(.cancel,id:7,now:0.02)
        s.event(.start,id:7,now:0.1)
        s.accept(ticket,plan:move,note:"expired",now:0.2)
        s.tick(3)
        precondition(canceled.writes.isEmpty)
        canceled.done()

        let fast=Mock()
        fast.start()
        fast.session.event(.cancel,id:7,now:0.04)
        fast.session.tick(0.15);fast.session.tick(0.5);fast.session.tick(0.8);fast.session.tick(1.0);fast.settle(1.0)
        fast.done()
        let w=Mock(), j=w.session
        w.parked()
        j.event(.start,id:8,now:0.3)
        j.event(.stop,id:7,now:0.4)
        j.tick(1.0)
        j.event(.stop,id:8,now:1.02)
        j.event(.start,id:9,now:1.15)
        j.tick(2.1)
        precondition(w.writes==[expected])
        j.event(.stop,id:9,now:2.2)
        j.tick(2.8)
        j.event(.start,id:10,now:2.85)
        j.tick(3);j.tick(3.3);j.tick(3.7)
        precondition(j.needsLookup)
        j.event(.cancel,id:10,now:3.8)
        w.done()
        print("Apple Pay simulation OK · cancel, success, stop, early cancel, stale callbacks and consecutive panels")
    }

    static func recovery() throws {
        let preview=Mock(), p=preview.session
        preview.parked(preview:true)
        p.tick(3.13)
        precondition(preview.frame==expected)
        p.tick(3.2);p.tick(3.4);p.tick(3.8);preview.settle(3.8)
        preview.done()
        let promoted=Mock(), a=promoted.session
        promoted.parked(preview:true)
        a.event(.start,id:9,now:1);a.tick(5)
        precondition(promoted.frame==expected && !a.preview)
        a.tick(602);a.tick(603);a.tick(604);a.tick(605)
        promoted.done()
        let denied=Mock()
        denied.store.fail=true
        denied.start()
        precondition(denied.writes.isEmpty)
        denied.done()
        let refused=Mock()
        refused.refuse=true
        refused.start();refused.session.tick(2)
        refused.done()
        let clamped=Mock()
        clamped.clamp=true
        clamped.start();clamped.session.tick(0.2);clamped.session.tick(0.4);clamped.session.tick(0.7);clamped.settle(0.7)
        clamped.done()
        let delayed=Mock()
        delayed.delayed=true
        delayed.start()
        delayed.session.release(0.03)
        delayed.delayed=false;delayed.frame=expected
        delayed.session.tick(0.5);delayed.session.tick(0.8);delayed.session.tick(1.1);delayed.settle(1.1)
        delayed.done()
        let later=Mock()
        later.delayed=true
        later.start()
        later.session.event(.cancel,id:7,now:0.2)
        later.session.tick(2.5)
        precondition(later.store.last != nil)
        later.frame=expected;later.delayed=false
        later.session.tick(3.0);later.session.tick(3.4);later.session.tick(3.6);later.settle(3.6)
        later.done()
        let stale=Mock()
        stale.parked()
        stale.missing=true
        stale.session.release(0.3)
        for i in 1...10 { stale.session.tick(Double(i)*2) }
        precondition(stale.session.phase == .retry)
        stale.session.checkRetry(25)
        precondition(stale.session.phase == .retry)
        stale.gone=true
        stale.session.checkRetry(27)
        precondition(!stale.session.busy && stale.writes.count==1 && stale.store.last==nil)
        let retry=Mock(), r=retry.session
        retry.parked()
        retry.missing=true
        r.release(0.3)
        for i in 1...10 { r.tick(Double(i)*2) }
        precondition(r.phase == .retry && r.needsReturn && !r.timerNeeded && retry.store.last != nil)
        retry.missing=false
        r.release(25);r.tick(26);r.tick(27);r.tick(28)
        retry.done()
        let manual=Mock()
        manual.parked()
        manual.frame.origin.x+=120
        manual.session.release(1)
        precondition(manual.writes.count==1 && !manual.session.busy && manual.store.last==nil)
        let replaced=Mock()
        replaced.parked()
        replaced.gone=true
        replaced.session.release(1)
        precondition(replaced.writes.count==1 && !replaced.session.busy && replaced.store.last==nil)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("CornerCheck-\(UUID())")
        defer { try? FileManager.default.removeItem(at:dir) }
        let journal=Journal(directory:dir)
        let crashed=Mock()
        crashed.parked()
        precondition(journal.save(crashed.store.last!))
        let pending=journal.load()!
        precondition(pending.key==key && pending.plausible(on:[display]))
        let revived=Journey(crashed,journal)
        revived.recover(pending,now:5)
        revived.tick(5.2);revived.tick(5.5);revived.tick(5.95)
        precondition(crashed.frame==origin && !revived.busy && journal.load()==nil)
        print("Recovery OK · preview, timeout, failed write, delay, clamp, retry, user drag, new process and restart")
    }

    static func parser() throws {
        for (msg,want) in [("State machine starting for mode: test",PayEvent.start),("Received cancel",.cancel),
                           ("State machine change state from A to PKPaymentAuthorizationStateSuccess B",.success),
                           ("Stop state machine",.stop),("State Events: Payment UI is occluded: false",.clear)] {
            let row=["subsystem":"com.apple.passkit","category":"PaymentAuth","eventMessage":msg]
            let bytes=try JSONSerialization.data(withJSONObject:row)
            precondition(PayEvent.parse(bytes)==want)
            var invalid=row;invalid["category"]="unrelated"
            let fake=try JSONSerialization.data(withJSONObject:invalid)
            precondition(PayEvent.parse(fake)==nil)
        }
        precondition(PayEvent.parse(Data("invalid".utf8))==nil)
    }
    static func paired() {
        let band=SideLayout.exclusion(panel:expected,screen:display,scale:2)!
        precondition(band.maxX==636)
        let end=SideLayout.frame(original:display,screen:display,avoiding:band)!
        precondition(end == CGRect(x:636,y:33,width:876,height:879))
        precondition(SideLayout.frame(original:end,screen:display,avoiding:band)==nil)
        let secondary=display.offsetBy(dx:-1920,dy:-1080)
        let other=SideLayout.exclusion(panel:expected.offsetBy(dx:-1920,dy:-1080),screen:secondary,scale:2)!
        precondition(SideLayout.frame(original:secondary,screen:secondary,avoiding:other)==end.offsetBy(dx:-1920,dy:-1080))
        for test in 0..<10 {
            let w=Mock(), safari=MockSafari(), j=w.session
            let pair=Pair(j) { route,automatic in
                precondition(route.parked==expected && w.frame==expected)
                guard test != 6 else {return .skip("no Safari")}
                return .use(Plan(window:safari,original:display,desired:end,dot:band))
            }
            let manual = test==3 || test==4
            if manual { j.tryPreview(now:0,arm:test==4) }
            else { pair.event(.start,id:12,now:0) }
            let t=j.takeTicket()!
            if test==2 { pair.event(.cancel,id:12,now:0.005) }
            j.accept(t,plan:move,note:"test",now:0.01)
            pair.tick(0.15)
            if test==5 { pair.event(.cancel,id:12,now:0.2) }
            pair.tick(0.36);pair.tick(0.71);pair.tick(0.96)
            if ![2,5,6].contains(test) { precondition(safari.frame==end && w.frame==expected,"pair start \(test)") }
            if test==4 { pair.event(.start,id:12,now:1) }
            if test==7 { safari.frame.origin.x -= 135 }
            if test==8 { pair.release(1.2) }
            else if test != 3 { pair.event(test==1 ? .success : .cancel,id:12,now:1.2) }
            if test==9 {
                pair.event(.start,id:21,now:1.28)
                pair.event(.stop,id:12,now:1.37)
                pair.tick(2.0)
                precondition(w.frame==expected && safari.frame==end)
                pair.event(.stop,id:21,now:2.1)
            }
            for n in 22...95 { pair.tick(Double(n)*0.1) }
            precondition(!pair.busy && !pair.timerNeeded,"pair busy \(test)")
            if test==7 { precondition(safari.frame==end.offsetBy(dx:-135,dy:0)) }
            else { precondition(safari.frame==display,"pair end \(test)") }
            if test==2 || test==6 { precondition(safari.count==0) }
            w.done()
        }
        // A second payment can open on a different window within the
        // cancellation grace period. Preserve the first Dot position.
        for scenario in 0...2 {
            let delayedSwitch=scenario != 0
            let panel=Mock(), first=MockSafari(), second=MockSafari()
            var calls=0
            let pair=Pair(panel.session) { _,automatic in
                precondition(automatic)
                calls+=1
                return .use(Plan(window:calls==1 ? first : second,original:display,desired:end,dot:band))
            }
            pair.event(.start,id:1,now:0)
            panel.session.accept(panel.session.takeTicket()!,plan:move,note:"",now:0.01)
            for n in 1...10 { pair.tick(Double(n)*0.10) }
            precondition(first.frame==end && second.frame==display)
            if scenario != 2 { pair.event(.cancel,id:1,now:1.1) }
            first.host=delayedSwitch
            pair.event(.start,id:2,now:1.2)
            if scenario==2 { pair.event(.cancel,id:1,now:1.25) }
            for n in 13...38 {
                if n==16 { first.host=false }
                pair.tick(Double(n)*0.10)
            }
            precondition(calls==2 && first.frame==display && second.frame==end && panel.writes==[expected])
            pair.event(.stop,id:2,now:4.0)
            for n in 41...63 { pair.tick(Double(n)*0.10) }
            precondition(first.frame==display && second.frame==display && !pair.busy)
            panel.done()
        }
        print("Paired Dot + Safari simulation OK · 13 scenarios, 1512×879 → 876×879 → 1512×879")
    }
    static func regression304() {
        // This Mac's measured transparent panel and calibrated pointer.
        let real=CGRect(x:732,y:-623,width:1138,height:1867)
        let cursor=CGPoint(x:1469.39453125,y:349.8828125)
        let pet=Anchor(point:cursor,panel:real)!.footprint(in:real)!
        let route=MovePlan.make(box:FloatBox(key:key,frame:real),pet:pet,screens:[display])!
        precondition(route.corner==CGRect(x:-665,y:-868,width:1138,height:1867))
        let band=SideLayout.exclusion(panel:route.corner,screen:display,scale:2)!
        let win=SideLayout.frame(original:display,screen:display,avoiding:band)!
        precondition(band.maxX==483 && win==CGRect(x:483,y:33,width:1029,height:879))
        precondition(win.minX-route.corner.maxX==10 && !win.intersects(route.corner))
        precondition(SideLayout.exclusion(panel:route.corner,screen:display,scale:1)!.maxX==493)
        precondition(SideLayout.exclusion(panel:route.corner,screen:display,scale:0)==nil)
        precondition(SideLayout.exclusion(panel:route.corner,screen:display,scale:.nan)==nil)
        precondition(SideLayout.exclusion(panel:real.offsetBy(dx:2000,dy:0),screen:display,scale:2)==nil)
        let small=CGRect(x:0,y:33,width:960,height:879)
        precondition(SideLayout.frame(original:small,screen:small,avoiding:band)==nil)
        // Replay two distinct starting positions, including the observed
        // 11-point incremental y drift when the pet was already near the top.
        for home in [real,route.corner.offsetBy(dx:0,dy:22),route.corner] {
            for delta:CGFloat in [0,11,22,33] {
                let p=MovePlan.make(box:FloatBox(key:key,frame:home),pet:route.petAt(home),screens:[display])!
                let mock=Mock(), j=mock.session, safari=MockSafari()
                mock.frame=home
                let pair=Pair(j) { current,auto in
                    precondition(auto && current.home==home && mock.frame==current.parked)
                    return .use(Plan(window:safari,original:display,desired:win,dot:band))
                }
                pair.event(.start,id:80,now:0)
                j.accept(j.takeTicket()!,plan:p,note:"pointer",now:0.01)
                for n in 1...12 { pair.tick(Double(n)*0.08) }
                precondition(safari.frame==win)
                mock.frame=route.corner.offsetBy(dx:0,dy:delta)
                pair.tick(1.4)
                precondition(j.plan?.home==home)
                mock.bias=delta
                pair.event(.cancel,id:80,now:1.5)
                for n in 20...90 { pair.tick(Double(n)*0.08) }
                precondition(mock.frame==home && safari.frame==display && !pair.busy && mock.store.last==nil)
            }
        }
        let rebound=Mock(), j=rebound.session
        rebound.parked()
        j.release(1)
        j.tick(1.16);j.tick(1.34)
        precondition(j.busy && rebound.store.last?.home==origin)
        rebound.frame.origin.y+=11
        rebound.settle(1.35,28)
        rebound.done()
        let constant=Mock()
        constant.parked();constant.fixedOffset=true;constant.bias=11
        constant.session.release(1);constant.settle(1,40)
        precondition(constant.returns==3)
        constant.done()
        for bias:CGFloat in [11,22,33] {
            let restart=Mock()
            restart.parked()
            restart.frame=origin.offsetBy(dx:0,dy:bias)
            restart.fixedOffset=true;restart.bias=bias
            let recovered=Journey(restart,restart.store)
            recovered.recover(restart.store.last!,now:2)
            precondition(recovered.phase == .retry && restart.writes.count==1)
            recovered.retryOriginal(2.1)
            for n in 22...65 { recovered.tick(Double(n)*0.10) }
            precondition(restart.frame==origin && !recovered.busy && restart.returns==3)
        }
        let lost=Mock()
        lost.parked()
        lost.session.release(1)
        lost.frame.origin.x-=200
        lost.settle(1,25)
        precondition(lost.session.phase == .retry && lost.store.last?.home == origin)
        lost.session.retryOriginal(5)
        lost.settle(5)
        lost.done()
        let drag=Mock()
        drag.parked()
        drag.frame.origin.y+=11;drag.dragging=true
        drag.session.tick(0.60);drag.dragging=false
        precondition(!drag.session.busy && drag.frame==expected.offsetBy(dx:0,dy:11) && drag.writes.count==1)
        print("3.0.4 regression OK · panel right 473, 20 px gap, 1512×879 → 1029×879 → 1512×879, 12 return cases, rebound, bias, retry, drag")
    }
    static func main() throws {
        geometry()
        regression304()
        paired()
        events()
        try recovery()
        try parser()
        print("Parser OK")
    }
}
