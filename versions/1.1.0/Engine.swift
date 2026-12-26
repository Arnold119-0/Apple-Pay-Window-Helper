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

protocol Host: AnyObject {
    var isHidden: Bool { get }
    var isTerminated: Bool { get }
    var isActive: Bool { get }
    func hide() -> Bool
    func unhide() -> Bool
}

final class Engine {
    enum Phase { case idle, checking, hiding, waiting, restoring, failed }
    private(set) var phase: Phase = .idle
    private(set) var note = "尚未检测到付款窗口"
    private var held: Host?
    private var blocked = false
    private var retried = false
    private var hasCleared = false
    private(set) var bounced = false
    private var due = Double.infinity
    private var deadline = Double.infinity
    private var attempts = 0
    private var hideTime = -Double.infinity
    private var endNote = ""
    private var wasHiddenByUs = false
    var active: Bool { phase != .idle }
    var needsRestore: Bool { held != nil }
    var isBlocked: Bool { blocked && phase == .waiting && (held != nil || bounced) }
    var host: () -> Host?
    init(host: @escaping () -> Host?) { self.host = host }

    func receive(_ event: PayEvent, now: Double) {
        if event == .start {
            // Consecutive sheets share the same restore token.
            phase = held == nil ? .checking : .waiting
            retried = false
            bounced = false
            hasCleared = false
            note = "正在检测 Apple Pay"
            attempts = 0
            blocked = false
            due = now + 0.65
            deadline = now + 600
            return
        }
        guard active, phase != .failed else { return }
        if phase == .restoring {
            if event == .success { due = max(due, now + 1.55) }
            return
        }
        switch event {
        case .blocked:
            guard !blocked else { return }
            blocked = true
            if held != nil && (phase == .waiting || phase == .hiding) {
                phase = .hiding
                due = now + 0.65
            } else if held == nil && !wasHiddenByUs {
                phase = .checking
                due = now + 0.65
            }
        case .clear:
            blocked = false
            if held != nil { hasCleared = true; note = "付款窗口已无遮挡" }
        case .success, .stop, .cancel:
            phase = .restoring
            if blocked && wasHiddenByUs && event != .success {
                endNote = "上次未确认解除遮挡"
            } else {
                endNote = hasCleared ? "避让后遮挡已解除" : (wasHiddenByUs ? "付款窗口已结束" : "本次未执行隐藏")
            }
            due = now + (event == .success ? 1.55 : 0.45)
            attempts = 0
        case .start: break
        }
    }

    func tick(_ now: Double) {
        guard active, phase != .failed else { return }
        if now >= deadline && phase != .restoring {
            release("已超时，结束本次检测", now: now)
            return
        }
        if let app = held, app.isTerminated {
            held = nil
            note = "原来的 Dot 已退出"
        }
        if phase == .waiting, let app = held, !app.isHidden && now >= hideTime + 0.9 {
            // Once someone else has shown the app, don't unhide a later manual hide.
            held = nil
        }
        guard now >= due else { return }
        switch phase {
        case .checking:
            phase = .waiting
            due = .infinity
            guard blocked else { note = "付款窗口无遮挡，无需隐藏"; return }
            guard let app = host(), !app.isTerminated, !app.isHidden else {
                bounced = true
                note = "未识别到可操作的 Dot"
                return
            }
            if app.hide() {
                held = app
                hideTime = now
                wasHiddenByUs = true
                phase = .hiding
                due = now + 0.8
                note = "已请求临时隐藏 Dot"
            } else {
                bounced = true
                note = "隐藏失败，可手动隐藏 Dot"
            }
        case .hiding:
            if let app = held, !app.isHidden, !app.isTerminated, blocked {
                // A client may order itself back on screen. Never fight a deliberate
                // switch to Dot, and never repeatedly hide it in a loop.
                if !retried && !app.isActive && app.hide() {
                    retried = true
                    hideTime = now
                    due = now + 0.9
                    note = "应用重新显示，重试一次"
                    return
                }
                bounced = true
                held = nil
            }
            if let app = held, !app.isHidden { held = nil }
            if blocked { bounced = true }
            phase = .waiting
            due = .infinity
            note = held?.isHidden == true ? (blocked ? "仍有遮挡，请手动隐藏 Dot" : "付款窗口已无遮挡") : (blocked ? "未能避让，请手动隐藏 Dot" : "付款窗口已无遮挡")
        case .restoring:
            release(endNote, now: now)
        case .waiting, .idle, .failed: break
        }
    }

    func release(_ reason: String, now: Double) {
        if let app = held, !app.isTerminated {
            endNote = reason
            phase = .restoring
            // AppKit updates isHidden on a later run-loop iteration.
            if !app.isHidden && now < hideTime + 0.9 && attempts == 0 {
                due = hideTime + 0.9
                return
            }
            if app.isHidden {
                if attempts >= 4 {
                    phase = .failed
                    attempts = 0
                    note = "恢复未成功，请手动恢复 Dot"
                    return
                }
                attempts += 1
                _ = app.unhide()
                due = now + 0.45
                note = "等待确认 Dot 已恢复"
                return
            }
        }
        note = reason + (wasHiddenByUs && !bounced ? " · 已恢复" : "")
        held = nil
        hideTime = -Double.infinity
        phase = .idle
        blocked = false
        attempts = 0
        wasHiddenByUs = false
        due = .infinity
        deadline = .infinity
    }
}
