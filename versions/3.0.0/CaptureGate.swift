/// Use one gate per event stream. Deliver callbacks, events and timer ticks
/// on the same serial queue and use the same monotonic clock for every call.
final class CaptureGate {
    private enum State {
        case idle
        case waiting(source: Int, token: Int, started: Double)
        case consumed(source: Int)
    }

    private var state = State.idle
    private var lastToken = 0
    private let timeout = 1.0

    var pending: Bool {
        if case .waiting = state { return true }
        return false
    }

    var source: Int? {
        switch state {
        case .idle: return nil
        case .waiting(let id, _, _), .consumed(let id): return id
        }
    }

    func begin(source: Int, now: Double) -> Int? {
        guard case .idle = state, now.isFinite else { return nil }
        lastToken += 1
        state = .waiting(source: source, token: lastToken, started: now)
        return lastToken
    }

    /// A late callback cannot consume the timer's opportunity to run the fallback.
    func accept(_ token: Int, now: Double) -> Bool {
        guard case .waiting(let id, let expected, let start) = state,
              token == expected, now >= start, now < start + timeout else { return false }
        state = .consumed(source: id)
        return true
    }

    func expire(now: Double) -> Int? {
        guard case .waiting(let id, _, let start) = state, now >= start + timeout else { return nil }
        state = .consumed(source: id)
        return id
    }

    func end(source: Int) -> Bool {
        guard self.source == source else { return false }
        reset()
        return true
    }

    func reset() {
        // Never reuse a token. A cancelled callback may arrive in a later session.
        state = .idle
    }
}
