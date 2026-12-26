import Foundation

final class Mock: Host {
    var isHidden = false
    var awayState: DotState = .minimized
    var overrideState: DotState?
    var observation: DotState { overrideState ?? (isHidden ? awayState : .original) }
    var isTerminated = false
    var isActive = false
    var refusesAsync = false
    var refusals = 0
    var hides = 0, shows = 0
    func hide() -> Bool { hides += 1; if !refusesAsync { isHidden = true }; return true }
    func unhide() -> Bool {
        if refusals > 0 { refusals -= 1; return false }
        shows += 1; if !refusesAsync { isHidden = false }; return true
    }
}

@main struct Check {
    static func checkEvidence() {
        func setup(_ mode: DotState, preview: Bool = false) -> (Mock, Engine) {
            let m = Mock(), e = Engine { m }
            m.awayState = mode
            e.receive(.start, now:0, preview:preview)
            e.receive(.blocked, now:0.01)
            e.tick(0.8)
            precondition(e.evidence.contains("效果未确认"))
            return (m,e)
        }
        for kind in [DotState.minimized, .moved] {
            let (_,e) = setup(kind)
            e.tick(2)
            precondition(e.evidence.contains(kind == .minimized ? "已确认最小化" : "已确认移位"))
            e.receive(.clear, now:2.2)
            precondition(e.evidence.contains("已确认解除"))
            e.receive(.cancel, now:3)
            e.tick(4)
            precondition(!e.evidence.contains("已确认回到原位"))
            e.tick(5)
            precondition(e.evidence.contains("已确认回到原位"))
            precondition(e.evidence.count <= 70 && e.evidence.split(separator:"\n").count == 3)
            e.receive(.start, now:6)
            precondition(!e.evidence.contains("已确认"))
        }
        let (_, noClear) = setup(.moved)
        noClear.tick(2)
        noClear.receive(.stop, now:7)
        noClear.tick(8); noClear.tick(9)
        precondition(noClear.evidence.contains("未确认解除") && noClear.evidence.contains("已确认回到原位"))
        let (_, preview) = setup(.moved, preview:true)
        preview.tick(2); preview.release("结束",now:4); preview.tick(5)
        precondition(preview.evidence.contains("试运行") && preview.evidence.contains("已确认回到原位"))
        let (m, unknown) = setup(.minimized)
        m.overrideState = .unknown
        unknown.tick(2); unknown.receive(.clear,now:3); unknown.receive(.stop,now:4)
        for t in 5...10 { unknown.tick(Double(t)) }
        precondition(m.shows == 0 && unknown.needsRestore && unknown.phase == .failed)
        precondition(unknown.evidence.contains("未确认回位") && !unknown.evidence.contains("已确认最小化"))
        m.overrideState = nil
        unknown.release("重试",now:11); unknown.tick(12)
        precondition(m.shows == 1 && unknown.evidence.contains("已确认回到原位"))
        let (drag, moved) = setup(.moved)
        moved.tick(2); drag.overrideState = .elsewhere
        moved.tick(3); moved.receive(.stop,now:4); moved.tick(5)
        precondition(drag.shows == 0 && moved.evidence.contains("未确认回位"))
        let (q, ignored) = setup(.minimized)
        q.isHidden = false; q.isActive = true
        ignored.tick(2); ignored.receive(.clear, now:3); ignored.receive(.cancel, now:4); ignored.tick(5)
        precondition(!ignored.evidence.contains("已确认回到原位") && !ignored.evidence.contains("已确认最小化"))
        let (_,again) = setup(.moved)
        again.receive(.clear, now:1); again.receive(.blocked,now:2); again.tick(3)
        again.receive(.success, now:4); again.tick(6); again.tick(7)
        precondition(again.evidence.contains("未确认解除"))
        print("PASS: independent AX action, PassKit status and return evidence, preview, unknown, user drag, refused action, reblocking")
    }
    static func main() {
        if CommandLine.arguments.contains("--predicate") { print(PayEvent.predicate); return }
        if CommandLine.arguments.contains("--replay") {
            var counts: [String:Int] = [:]
            while let line = readLine() {
                if let event = PayEvent.parse(Data(line.utf8)) {
                    counts[String(describing: event),default:0] += 1
                }
            }
            print("Recognized events only:", counts)
            return
        }
        checkEvidence()
        for end in [PayEvent.success,.cancel,.stop] {
            let m = Mock(), e = Engine { m }
            e.receive(.start, now: 0); e.receive(.blocked, now: 0.03)
            e.tick(0.2); precondition(!m.isHidden)
            e.tick(0.7); precondition(m.isHidden)
            e.receive(.clear, now: 0.8); e.tick(1.7)
            e.receive(.blocked, now: 3); e.tick(4); precondition(m.hides == 1)
            e.receive(end, now: 5); e.receive(.stop, now: 5.1)
            e.tick(5.2); precondition(m.isHidden)
            e.tick(7); e.tick(7.6); precondition(!m.isHidden && m.shows == 1 && !e.active)
            e.receive(.blocked, now: 8); e.tick(9); precondition(m.hides == 1)
        }
        let m = Mock(), e = Engine { m }
        func begin(_ time: Double) {
            e.receive(.start, now: time); e.receive(.blocked, now: time)
            e.tick(time+1)
        }
        e.receive(.start, now: 0); e.receive(.blocked, now: 0); e.receive(.clear, now: 0.35); e.tick(1)
        precondition(m.hides == 0)
        e.receive(.blocked,now: 2); e.tick(3); precondition(m.isHidden)
        e.receive(.success,now: 4); begin(4.5); e.tick(6)
        precondition(m.hides == 1 && m.shows == 0)
        e.tick(650); e.tick(651); precondition(m.shows == 1)
        m.isHidden = true; begin(700); e.release("pause", now: 701)
        precondition(m.hides == 1 && m.shows == 1 && m.isHidden)
        m.isHidden = false; begin(710); e.release("pause",now: 711); e.tick(712)
        precondition(m.shows == 2)
        begin(720); m.refusals = 1; e.release("test", now: 721); e.tick(722); e.tick(723)
        precondition(m.shows == 3)
        begin(730); m.isTerminated = true; e.release("test", now: 732); precondition(m.shows == 3)
        precondition(e.evidence.contains("原窗口失效，未确认回位"))
        let n = Engine { nil }
        n.receive(.start, now: 1); n.receive(.blocked,now: 1); n.tick(2); n.release("pause",now: 3)
        precondition(!n.active)
        precondition(PayEvent.parse(Data("bad line".utf8)) == nil)
        precondition(PayEvent.parse(Data(#"{"subsystem":"com.apple.passkit","category":"PaymentAuth","eventMessage":"State machine starting for mode: PKPaymentAuthorizationModeNative"}"#.utf8)) == .start)
        for active in [false,true] {
            let c = Mock(), d = Engine { c }
            d.receive(.start,now:0); d.receive(.blocked,now:0); d.tick(1)
            c.isHidden = false; c.isActive = active
            d.tick(2)
            precondition(c.hides == (active ? 1 : 2))
            c.isHidden = false; d.tick(3); d.tick(4)
            precondition(d.bounced && c.hides <= 2)
            d.receive(.cancel,now:5); d.tick(6); precondition(!d.active && c.shows == 0)
        }
        print("PASS: one bounded retry, frontmost app respected, no repeated hides")
        let f = Mock(), g = Engine { f }
        g.receive(.start,now:0); g.receive(.blocked,now:0); g.tick(1)
        g.receive(.clear,now:1.05); f.isHidden = false; g.receive(.blocked,now:1.2)
        g.tick(1.5); precondition(f.hides == 1)
        g.tick(2); precondition(f.hides == 2)
        f.isHidden = false; g.tick(3); f.isHidden = true
        g.receive(.stop,now:3.1); g.tick(4)
        precondition(f.shows == 0 && f.isHidden && !g.note.contains("已解除"))
        print("PASS: re-occlusion, do not override subsequent user hide")
        let a = Mock(), b = Engine { a }
        a.refusesAsync = true
        b.receive(.start,now: 0); b.receive(.blocked,now: 0.6); b.tick(0.8)
        b.receive(.clear,now: 1); b.tick(1.4); precondition(a.hides == 0)
        b.receive(.blocked,now: 2); b.tick(2.7)
        b.release("disconnected", now:2.71); precondition(b.needsRestore)
        a.isHidden = true; b.tick(3.7); precondition(b.needsRestore && a.shows == 1)
        a.isHidden = false; b.tick(4.4); precondition(!b.needsRestore)
        a.refusesAsync = false
        b.receive(.start,now:5); b.receive(.blocked,now:5.01); b.tick(6)
        b.receive(.clear,now:6.1); b.receive(.success,now:7)
        b.receive(.blocked,now:8.2); b.tick(8.3); precondition(a.isHidden)
        b.tick(8.6); b.tick(9.2); precondition(!a.isHidden && !b.active)
        b.receive(.start,now:10); b.receive(.blocked,now:10); b.tick(11)
        a.refusals = 4
        b.receive(.stop,now:12)
        for t in 13...18 { b.tick(Double(t)) }
        precondition(b.phase == .failed && b.needsRestore)
        b.release("manual",now:19); b.tick(20)
        precondition(!b.needsRestore && !a.isHidden)
        print("PASS: late occlusion, stream loss, delayed hide / unhide, success without stop, manual retry")
        print("PASS: success, cancel, stop, animation, no overlay, delayed block, repeated dismissal, consecutive sheets, timeout, pre-hidden, pause, restore retry, host exit, missing app, parser")
    }
}
