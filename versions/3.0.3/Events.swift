import Foundation

// Keep the subprocess filter as narrow as the parser. Never request transaction fields.
enum PayEvent: Equatable {
    case start, blocked, clear, success, cancel, stop
    static let predicate = """
    subsystem == "com.apple.passkit" AND category == "PaymentAuth" AND process == "com.apple.PassKit.PaymentAuthorizationUIExtension" AND (eventMessage BEGINSWITH "State machine starting for mode:" OR eventMessage == "Stop state machine" OR eventMessage == "Received cancel" OR eventMessage == "State Events: Payment UI is occluded: true" OR eventMessage == "State Events: Payment UI is occluded: false" OR (eventMessage BEGINSWITH "State machine change state from " AND (eventMessage CONTAINS " to PKPaymentAuthorizationStateSuccess " OR eventMessage CONTAINS " to PKPaymentAuthorizationStateCancel ")))
    """
    static func parse(_ line: Data) -> Self? {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              (obj["subsystem"] as? String) == "com.apple.passkit",
              (obj["category"] as? String) == "PaymentAuth",
              let text = obj["eventMessage"] as? String else { return nil }
        switch text {
        case "Stop state machine": return .stop
        case "Received cancel": return .cancel
        case "State Events: Payment UI is occluded: true": return .blocked
        case "State Events: Payment UI is occluded: false": return .clear
        default:
            if text.hasPrefix("State machine starting for mode:") { return .start }
            if text.hasPrefix("State machine change state from ") {
                if text.contains(" to PKPaymentAuthorizationStateSuccess ") { return .success }
                if text.contains(" to PKPaymentAuthorizationStateCancel ") { return .cancel }
            }
            return nil
        }
    }
}
