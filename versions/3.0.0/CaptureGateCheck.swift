// swiftc CaptureGate.swift CaptureGateCheck.swift -o /tmp/CaptureGateCheck
@main
enum CaptureGateCheck {
    private static func acceptedOnce() {
        let gate = CaptureGate()
        precondition(gate.source == nil && !gate.pending)
        precondition(!gate.end(source: 0) && gate.expire(now: 0) == nil)
        let token = gate.begin(source: 0, now: 10)!
        precondition(gate.source == 0 && gate.pending)
        precondition(gate.begin(source: 0, now: 10.1) == nil)
        precondition(gate.begin(source: 9, now: 10.2) == nil)
        precondition(!gate.end(source: 9))
        precondition(!gate.accept(token + 1, now: 10.3))
        precondition(gate.expire(now: 10.99) == nil && gate.pending)
        precondition(gate.accept(token, now: 10.999))
        precondition(!gate.pending && gate.source == 0)
        precondition(!gate.accept(token, now: 10.999))
        precondition(gate.expire(now: 11) == nil)
        precondition(gate.begin(source: 0, now: 12) == nil)
        precondition(gate.begin(source: 9, now: 12) == nil)
        precondition(!gate.end(source: 9) && gate.end(source: 0))
        precondition(!gate.end(source: 0) && gate.source == nil)
    }

    private static func timedOutOnce() {
        // At the deadline, either delivery order must trigger exactly one fallback.
        for callbackFirst in [true, false] {
            let gate = CaptureGate()
            let token = gate.begin(source: 11, now: 1)!
            precondition(gate.expire(now: 1.999) == nil)
            if callbackFirst {
                precondition(!gate.accept(token, now: 2) && gate.pending)
                precondition(!gate.accept(token, now: 2.1))
            }
            precondition(gate.expire(now: callbackFirst ? 2.2 : 2) == 11)
            precondition(gate.source == 11 && !gate.pending)
            precondition(!gate.accept(token, now: 2.3))
            precondition(gate.expire(now: 3) == nil && !gate.end(source: 12))
            precondition(gate.begin(source: 11, now: 4) == nil)
            precondition(gate.begin(source: 12, now: 4) == nil)
            precondition(gate.end(source: 11))
            let next = gate.begin(source: 12, now: 5)!
            precondition(!gate.accept(token, now: 5.1) && !gate.end(source: 11))
            precondition(gate.accept(next, now: 5.2))
        }
    }

    private static func cancellation() {
        let gate = CaptureGate()
        let cancelled = gate.begin(source: 42, now: 0)!
        precondition(gate.end(source: 42) && !gate.pending)
        precondition(!gate.accept(cancelled, now: 0.1))
        precondition(gate.expire(now: 1) == nil)
        let abandoned = gate.begin(source: 42, now: 2)!
        gate.reset()
        gate.reset()
        precondition(gate.source == nil && !gate.pending)
        let replacement = gate.begin(source: 42, now: 2.5)!
        precondition(Set([cancelled, abandoned, replacement]).count == 3)
        precondition(!gate.accept(abandoned, now: 2.6))
        precondition(!gate.accept(cancelled, now: 2.7))
        precondition(gate.expire(now: 3) == nil && gate.pending)
        precondition(gate.accept(replacement, now: 3.1))
        gate.reset()
        precondition(gate.begin(source: 43, now: 4) != nil)
        precondition(!gate.end(source: 42) && gate.source == 43)
        precondition(gate.end(source: 43) && gate.expire(now: 5) == nil)
    }

    static func main() {
        acceptedOnce()
        timedOutOnce()
        cancellation()
        print("CaptureGate checks passed: acceptance, timeout, cancellation and source isolation.")
    }
}
