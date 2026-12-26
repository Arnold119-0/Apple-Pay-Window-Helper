import Foundation

/// Main-thread state for a single PassKit request (or an explicit preview).
/// A delayed callback can't start a session after its payment sheet has closed.
final class VisionFlow {
    private let gate = CaptureGate()
    private var generation: Int?
    private var queued: PayEvent?
    private var started = 0.0
    private(set) var issued = false
    static let preview = -1
    var outstanding:Bool { gate.pending }
    var source:Int? { gate.source }
    var token:Int? { gate.pending ? generation : nil }

    func start(_ id:Int, now:Double) -> Int? {
        guard let ticket=gate.begin(source:id,now:now) else { return nil }
        generation=ticket; started=now; issued=false; queued=nil
        return ticket
    }
    func markIssued(_ ticket:Int) -> Bool {
        guard token == ticket, !issued else { return false }
        issued=true
        return true
    }
    func valid(_ ticket:Int,now:Double) -> Bool {
        token == ticket && now >= started && now-started < 1.0
    }
    func finish(_ ticket:Int, now:Double) -> (Int,PayEvent?)? {
        guard let id=source, gate.accept(ticket,now:now) else { return nil }
        return consume(id)
    }
    func expire(_ now:Double) -> (Int,PayEvent?)? {
        guard let id=gate.expire(now:now) else { return nil }
        return consume(id)
    }
    private func consume(_ id:Int) -> (Int,PayEvent?) {
        let flag=queued
        if id == Self.preview { reset() }
        return (id,flag)
    }
    // Returns true if an existing, committed Session should receive the signal.
    func forward(_ event:PayEvent, source id:Int) -> Bool {
        guard source == id else { return false }
        let committed = !gate.pending
        switch event {
        case .cancel,.success,.stop: reset()
        case .clear,.blocked: if !committed { queued=event }
        case .start: return false
        }
        return committed
    }
    func reset() {
        gate.reset(); queued=nil; generation=nil; issued=false
    }
}
