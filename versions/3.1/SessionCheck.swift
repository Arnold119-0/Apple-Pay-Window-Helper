import Foundation

// swiftc Events.swift Session.swift SessionCheck.swift -o /tmp/SessionCheck
// All times are simulated seconds. No AX, application, or log access.
private let original = CGRect(x: 0, y: 25, width: 1440, height: 850)
private let desired = CGRect(x: 214, y: 25, width: 1226, height: 850)
private let dot = CGRect(x: 0, y: 125, width: 200, height: 480)

private final class MockWindow: BrowserWindow {
    enum Write { case size, origin }
    var frame = original
    var state: WindowState?
    var host = true
    var dragging = false
    var stagedWrites: Bool = false
    var shiftOnShrink = false
    var refuseSize = false
    var refuseOrigin = false
    var delaySize = false
    var writes = [Write]()
    var selections = [Bool]()

    func read() -> WindowState { state ?? .ready(frame) }
    func stillOverlaps(_ original:CGRect,dot:CGRect) -> Bool { true }
    func currentPaymentHost() -> Bool { host }
    func setSize(_ size: CGSize) -> Bool {
        writes.append(.size)
        guard !refuseSize else { return false }
        if !delaySize {
            if shiftOnShrink && size.width < frame.width {
                frame = frame.offsetBy(dx: 6, dy: 4)
            }
            frame.size = size
        }
        return true
    }
    func setOrigin(_ point: CGPoint) -> Bool {
        writes.append(.origin)
        guard !refuseOrigin else { return false }
        frame.origin = point
        return true
    }

    func session() -> Session {
        Session { payment in
            self.selections.append(payment)
            return .use(Plan(window: self, original: original, desired: desired, dot: dot))
        }
    }
}

@main
enum SessionCheck {
    private static func active() -> (MockWindow, Session) {
        let w = MockWindow(), s = w.session()
        s.event(.start, now: 0)
        s.tick(0.25)
        precondition(s.mode == .payment && s.timerNeeded && s.needsRestore)
        precondition(w.frame == desired && !w.frame.intersects(dot))
        precondition(w.writes == [.size, .origin] && w.selections == [true])
        return (w, s)
    }

    private static func done(_ s: Session, _ w: MockWindow, line: UInt = #line) {
        precondition(!s.busy && !s.timerNeeded && !s.needsRestore, "Still active at line \(line)")
        precondition(w.frame == original, "Wrong final frame at line \(line): \(w.frame)")
    }

    private static func payment() {
        let (w, s) = active()
        s.event(.blocked, now: 0.3)
        precondition(s.occlusion.contains("有遮挡"))
        s.event(.clear, now: 0.4)
        precondition(s.occlusion.contains("无遮挡"))
        s.event(.cancel, now: 1)
        s.event(.stop, now: 1.2)
        s.tick(1.45)
        precondition(s.mode == .closing && w.frame == desired)
        s.tick(1.5)
        precondition(w.writes == [.size, .origin, .origin, .size] && s.needsRestore)
        s.tick(1.8)
        done(s, w)

        for stopFirst in [false, true] {
            let (window, session) = active()
            if stopFirst { session.event(.stop, now: 0.8) }
            session.event(.success, now: 1)
            session.event(.stop, now: 1.05)
            session.event(.stop, now: 2.2)
            session.tick(2.39)
            precondition(session.mode == .closing && window.frame == desired)
            session.tick(2.41)
            session.tick(2.7)
            done(session, window)
        }

        let (again, sheets) = active()
        sheets.event(.success, now: 1)
        sheets.event(.start, now: 1.3, source: 12)
        sheets.event(.stop, now: 1.4, source: 0)
        sheets.tick(3)
        precondition(sheets.mode == .payment && again.selections == [true])
        precondition(again.frame == desired && again.writes.count == 2)
        sheets.event(.stop, now: 4, source: 12)
        sheets.tick(4.5)
        sheets.tick(4.8)
        done(sheets, again)
    }

    private static func otherApp() {
        let w = MockWindow(), s = w.session()
        s.event(.start, now: 0, source: 11)
        s.tick(0.3)
        s.event(.clear, now: 0.4, source: 11)
        let status = s.occlusion
        s.event(.start, now: 0.85, source: 33)
        s.event(.cancel, now: 0.9, source: 33)
        w.host = false
        s.event(.start, now: 1, source: 22)
        s.event(.blocked, now: 1.1, source: 22)
        s.event(.cancel, now: 1.2, source: 22)
        s.event(.success, now: 1.3, source: 22)
        s.event(.stop, now: 1.4, source: 22)
        s.tick(4)
        precondition(s.mode == .payment && s.occlusion == status)
        precondition(w.frame == desired && w.writes.count == 2 && w.selections == [true])
        // Safari can still close its own payment sheet in the background.
        s.event(.cancel, now: 5, source: 11)
        s.tick(5.5)
        s.tick(5.8)
        done(s, w)
    }

    private static func ownership() {
        for closing in [false, true] {
            let (w, s) = active()
            if closing { s.event(.cancel, now: 1) }
            let userFrame = desired.offsetBy(dx: -100, dy: 10)
            w.frame = userFrame
            s.tick(2)
            s.release(3)
            precondition(!s.busy && !s.needsRestore && w.frame == userFrame && w.writes.count == 2)
        }

        let (drag, manual) = active()
        let manualOrigin = CGRect(origin: original.origin, size: desired.size)
        drag.frame = manualOrigin
        manual.event(.cancel, now: 1)
        manual.tick(2)
        precondition(drag.frame == manualOrigin && !manual.busy && drag.writes.count == 2)
        let (gone, session) = active()
        gone.state = .gone
        session.release(1)
        session.tick(3)
        precondition(!session.busy && gone.writes.count == 2 && gone.selections == [true])

        // A non-Safari host, full-screen window or stale selection must prevent the first write.
        for (host, state) in [(false, WindowState.ready(original)), (true, .unavailable), (true, .ready(desired))] {
            let w = MockWindow(), s = w.session()
            w.state = state
            w.host = host
            s.event(.start, now: 0)
            s.event(.stop, now: 1)
            s.tick(2)
            precondition(w.writes.isEmpty)
            done(s, w)
        }

        let skipped = Session { _ in .skip("No overlap") }
        skipped.start(.preview, now: 0)
        precondition(!skipped.busy)
        skipped.event(.start, now: 1)
        precondition(!skipped.needsRestore)
        skipped.tick(10)
        precondition(!skipped.busy)
    }

    private static func windowOffsets() {
        // Safari may move the origin synchronously while accepting the size.
        let shifted = MockWindow(), session = shifted.session()
        shifted.shiftOnShrink = true
        session.event(.start, now: 0)
        session.tick(0.25)
        precondition(shifted.frame == desired && shifted.writes == [.size, .origin])
        session.event(.cancel, now: 1)
        session.tick(1.5)
        session.tick(1.8)
        done(session, shifted)

        // Only an early, unassisted edge snap should be reversed on cancellation.
        for (when, dragging) in [(0.25, false), (0.25, true), (1.5, false)] {
            let w = MockWindow(), s = w.session()
            s.event(.start, now: 0)
            precondition(w.frame == desired)
            if when > 0.25 { s.tick(0.25) }
            let moved = desired.offsetBy(dx: 5, dy: 0)
            w.dragging = dragging
            w.frame = moved
            s.tick(when)
            w.dragging = false
            s.tick(1.9)
            let automatic = when == 0.25 && !dragging
            if automatic { precondition(s.mode == .payment && s.needsRestore) }
            s.event(.cancel, now: 2)
            s.tick(2.5)
            s.tick(2.8)
            if automatic {
                done(s, w)
            } else {
                precondition(!s.busy && !s.needsRestore && w.frame == moved)
                precondition(w.writes == [.size, .origin], "Overrode a manual move at \(when)s")
            }
        }
    }

    private static func sizeRollbacks() {
        // Safari kept the requested position but rolled back the shrink before
        // our first check. The same geometry during a drag belongs to the user.
        for dragging in [false, true] {
            let w = MockWindow(), s = w.session()
            s.event(.start, now: 0)
            precondition(w.frame == desired && w.writes == [.size, .origin])
            let reverted = CGRect(origin: desired.origin, size: original.size)
            w.frame = reverted
            w.dragging = dragging
            s.tick(0.25)
            w.dragging = false
            s.tick(0.55)
            s.tick(0.85)
            if dragging {
                precondition(w.frame == reverted && w.writes == [.size, .origin])
            } else {
                precondition(s.mode == .payment && s.needsRestore && w.frame == desired)
                precondition(w.writes == [.size, .origin, .size])
            }
            s.event(.cancel, now: 1)
            s.tick(1.5)
            s.tick(1.8)
            s.tick(2.3)
            if dragging {
                precondition(!s.busy && !s.needsRestore && w.frame == reverted)
                precondition(w.writes == [.size, .origin])
            } else {
                done(s, w)
            }
        }

        // A successful expansion can also be undone before its confirmation.
        let (w, s) = active()
        s.event(.cancel, now: 1)
        s.tick(1.5)
        precondition(w.frame == original && s.needsRestore)
        w.frame.size = desired.size
        s.tick(1.8)
        precondition(w.frame == original && w.writes == [.size, .origin, .origin, .size, .size])
        s.tick(2.3)
        done(s, w)
    }

    private static func stagedAdjustment() {
        let w = MockWindow(), s = w.session()
        w.stagedWrites = true
        let smallAtHome = CGRect(origin: original.origin, size: desired.size)
        s.event(.start, now: 0)
        precondition(w.frame == smallAtHome && w.writes == [.size])
        s.tick(0.25)
        precondition(w.frame == desired && w.writes == [.size, .origin])
        s.tick(0.55)
        precondition(s.mode == .payment && s.needsRestore && w.frame == desired)
        s.event(.cancel, now: 1)
        s.tick(1.5)
        precondition(w.frame == smallAtHome && w.writes == [.size, .origin, .origin])
        s.tick(1.8)
        precondition(w.frame == original && w.writes == [.size, .origin, .origin, .size])
        s.tick(2.3)
        s.tick(3)
        done(s, w)
    }

    private static func stageEdgeCases() {
        for shift in [true,false] {
            let w = MockWindow(), s = w.session()
            w.stagedWrites = true
            w.shiftOnShrink = shift
            s.event(.start,now:0)
            w.dragging = !shift
            s.tick(0.25)
            w.dragging = false
            s.tick(0.55)
            s.tick(0.85)
            precondition(w.frame == desired && s.needsRestore)
            s.event(.cancel,now:1)
            s.tick(1.5)
            s.tick(1.8)
            s.tick(2.3)
            done(s,w)
        }
    }

    private static func stagedOriginReturn() {
        // Safari may return just the origin on either side of cancellation.
        // A drag to the same coordinates must preserve the smaller size.
        for (beforeCancel, dragging) in [(false, false), (true, false), (true, true)] {
            let w = MockWindow(), s = w.session()
            w.stagedWrites = true
            s.event(.start, now: 0)
            s.tick(0.25)
            s.tick(0.55)
            precondition(w.frame == desired && w.writes == [.size, .origin])
            if beforeCancel {
                w.dragging = dragging
                w.frame.origin = original.origin
                s.tick(0.85)
                w.dragging = false
            }
            s.event(.cancel, now: 1)
            if !beforeCancel { w.frame.origin = original.origin }
            s.tick(1.5)
            s.tick(1.8)
            s.tick(2.5)
            if dragging {
                precondition(w.frame == CGRect(origin: original.origin, size: desired.size))
                precondition(w.writes == [.size, .origin] && !s.busy && !s.needsRestore)
            } else {
                done(s, w)
            }
        }
    }

    private static func delayedHost() {
        let w = MockWindow()
        let s = Session { payment in
            w.selections.append(payment)
            if w.selections.count <= 2 { return .retryHost("Safari 未在前台，未调整") }
            return .use(Plan(window: w, original: original, desired: desired, dot: dot))
        }
        s.event(.start, now: 0, source: 51)
        for t in stride(from: 0.16, through: 1.25, by: 0.16) { s.tick(t) }
        s.tick(1.25)
        precondition(w.selections == [true, true, true])
        precondition(s.mode == .payment && s.needsRestore && w.frame == desired)
        precondition(w.writes == [.size, .origin])
        s.event(.cancel, now: 1.5, source: 51)
        s.tick(2)
        s.tick(2.3)
        done(s, w)
    }

    private static func failedWrites() {
        let partial = MockWindow(), p = partial.session()
        partial.refuseOrigin = true
        p.event(.start, now: 0)
        precondition(partial.frame == CGRect(origin: original.origin, size: desired.size))
        p.tick(0.3)
        p.tick(1.2)
        p.tick(1.5)
        precondition(partial.writes == [.size, .origin, .size])
        done(p, partial)

        let rejected = MockWindow(), r = rejected.session()
        rejected.refuseSize = true
        r.event(.start, now: 0)
        for t in 1...5 { r.tick(Double(t)) }
        r.release(6)
        precondition(rejected.writes == [.size, .size])
        done(r, rejected)

        // A successful AX response can precede the actual resize. An immediate
        // pause must keep ownership until a late change can be undone.
        let delayed = MockWindow(), d = delayed.session()
        delayed.delaySize = true
        d.event(.start, now: 0)
        d.release(0.1)
        precondition(d.needsRestore && delayed.frame == original)
        delayed.delaySize = false
        delayed.frame.size = desired.size
        d.tick(0.9)
        d.tick(1.2)
        precondition(delayed.writes == [.size, .size])
        done(d, delayed)

        let late = MockWindow(), wait = late.session()
        late.delaySize = true; wait.start(.preview, now:0)
        wait.tick(0.6); wait.release(0.92)
        precondition(wait.needsRestore)
        late.delaySize = false; late.frame.size = desired.size
        wait.tick(1.6); wait.tick(2)
        done(wait,late)
        let (hidden, session) = active()
        hidden.state = .unavailable
        session.event(.cancel, now: 1)
        session.tick(1.5)
        precondition(hidden.writes.count == 2 && session.needsRestore)
        hidden.state = nil
        session.tick(1.8)
        session.tick(2.3)
        done(session, hidden)

        // Full screen or lost access can make a window temporarily unreadable.
        // A rejected expansion leaves an intermediate frame that is still ours.
        for unavailable in [true, false] {
            let (w, s) = active()
            if unavailable { w.state = .unavailable } else { w.refuseSize = true }
            s.release(1)
            for t in 1...6 { s.tick(1 + 3 * Double(t)) }
            precondition(s.mode == .retry && s.needsRestore && !s.timerNeeded)
            precondition(w.writes.count == (unavailable ? 2 : 2 + 1 + 6))
            let attempts = w.writes
            s.event(.start, now: 20)
            s.tick(1000)
            precondition(w.writes == attempts && w.selections == [true])
            w.state = nil
            w.refuseSize = false
            s.release(1001)
            s.tick(1002)
            done(s, w)
        }
    }

    private static func lateRecovery() {
        let w = MockWindow(), s = w.session()
        w.stagedWrites=true
        s.event(.start,now:0)
        w.host=false
        s.tick(0.15);s.tick(0.9)
        precondition(w.writes == [.size,.size])
        done(s,w)
        for scenario in 0...4 {
            let (b,t) = active()
            b.state = .unavailable
            t.release(1)
            for k in 1...8 { t.tick(1 + Double(k)*3) }
            precondition(t.mode == .retry)
            t.checkRetry(31)
            precondition(t.mode == .retry && b.writes.count==2)
            b.state = nil
            switch scenario {
            case 0: b.state = .gone
            case 1: b.frame = original
            case 2: b.frame.origin.x += 40
            case 3: break
            default: b.refuseOrigin = true
            }
            t.checkRetry(32)
            for k in 1...9 { t.tick(32 + Double(k)*3) }
            if scenario == 4 {
                let saved=b.writes
                t.checkRetry(70)
                precondition(t.mode == .retry && b.writes==saved)
                b.refuseOrigin=false
                t.release(72);t.tick(73)
            }
            precondition(!t.busy)
            if scenario < 3 { precondition(b.writes.count==2) }
            else { done(t,b) }
        }
        print("Safari checks passed: disappearing sheet, closed window, manual adjustment and bounded recovery.")
    }
    private static func timers() {
        for (kind, limit) in [(Session.Mode.preview, 3.2), (.armed, 60), (.payment, 600)] {
            let w = MockWindow(), s = w.session()
            s.start(kind, now: 0)
            s.tick(limit - 0.1)
            precondition(s.mode == kind && s.remaining(limit - 0.1) == 1)
            precondition(w.selections == [kind == .payment] && w.frame == desired)
            s.tick(limit)
            s.tick(limit + 0.3)
            done(s, w)
        }
        let (w, paused) = active()
        paused.release(1)
        paused.tick(1.3)
        done(paused, w)

        let trans = MockWindow(), t = trans.session()
        t.start(.armed,now:0)
        trans.host = false
        t.event(.start,now:1,source:101)
        trans.host = true
        t.tick(1.4)
        precondition(t.mode == .payment)
        t.event(.cancel,now:2,source:101)
        t.tick(2.5)
        trans.frame.origin.x += 4
        t.tick(2.8)
        t.tick(3.3)
        done(t,trans)
        let armed = MockWindow(), s = armed.session()
        s.start(.armed, now: 0)
        armed.host = false
        s.event(.start, now: 1)
        s.event(.cancel, now: 2)
        s.event(.stop, now: 3)
        s.tick(4)
        precondition(s.mode == .armed && armed.frame == desired)
        armed.host = true
        s.event(.start, now: 59)
        s.tick(61)
        precondition(s.mode == .payment && armed.selections == [false] && armed.writes.count == 2)
        s.event(.stop, now: 62)
        s.tick(63)
        s.tick(64)
        done(s, armed)
    }

    private static func parser() throws {
        func parse(_ message: String, subsystem: String = "com.apple.passkit",
                   category: String = "PaymentAuth") throws -> PayEvent? {
            let row = ["subsystem": subsystem, "category": category, "eventMessage": message]
            return PayEvent.parse(try JSONSerialization.data(withJSONObject: row))
        }
        let messages: [(String, PayEvent?)] = [
            ("State machine starting for mode: PKPaymentAuthorizationModeNative", .start),
            ("State Events: Payment UI is occluded: true", .blocked),
            ("State Events: Payment UI is occluded: false", .clear),
            ("State machine change state from A to PKPaymentAuthorizationStateSuccess (1)", .success),
            ("State machine change state from A to PKPaymentAuthorizationStateCancel (1)", .cancel),
            ("Received cancel", .cancel), ("Stop state machine", .stop),
            ("Stop state machine extra", nil),
            ("State machine change state from PKPaymentAuthorizationStateSuccess to A", nil),
            ("Unrelated to PKPaymentAuthorizationStateSuccess (1)", nil)
        ]
        for (text, expected) in messages {
            let result = try parse(text)
            precondition(result == expected, "Unexpected event for \(text)")
        }
        let wrongSource = try parse("Received cancel", subsystem: "other")
        let wrongCategory = try parse("Stop state machine", category: "other")
        precondition(wrongSource == nil && wrongCategory == nil)
        for bad in ["bad JSON", "[]", "{}",
                    #"{"subsystem":"com.apple.passkit","category":"PaymentAuth","eventMessage":true}"#] {
            precondition(PayEvent.parse(Data(bad.utf8)) == nil)
        }
    }

    static func main() throws {
        payment()
        otherApp()
        ownership()
        windowOffsets()
        sizeRollbacks()
        stagedAdjustment()
        stageEdgeCases()
        stagedOriginReturn()
        delayedHost()
        failedWrites()
        lateRecovery()
        timers()
        try parser()
        print("Session checks passed: payment, ownership, failed writes, retries, timers and parser.")
    }
}
