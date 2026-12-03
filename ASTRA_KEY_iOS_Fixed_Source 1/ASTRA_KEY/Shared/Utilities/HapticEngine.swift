import UIKit

/// Extension-safe tactile feedback engine for key presses and AI confirmations.
///
/// Why it felt poor before and what changed:
/// - Generators were never `prepare()`d, so the Taptic Engine was often asleep and the first taps
///   after a pause arrived late or not at all. Every generator is now kept warm after each use and
///   when the keyboard appears.
/// - Letter keys used a soft `.light` impact at 65% intensity, which feels mushy. Keys now use a
///   short, crisp `.rigid` tap (closest to the system keyboard), with a slightly stronger tap for
///   modifier keys so the two are distinguishable.
/// - Holding backspace fired a full impact every 85 ms, which buzzed. Auto-repeat now uses a much
///   lighter tick, and bursts are throttled so feedback never piles up faster than the motor can render it.
///
/// Note: iOS only delivers haptics to keyboard extensions when "Allow Full Access" is on.
@MainActor
public final class HapticEngine {
    public static let shared = HapticEngine()

    private let keyImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let specialImpact = UIImpactFeedbackGenerator(style: .medium)
    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private var lastKeyTapTime: CFTimeInterval = 0
    private var lastRepeatTime: CFTimeInterval = 0

    /// Minimum spacing between two impacts; faster taps would merge into one muddy buzz.
    private let minimumTapInterval: CFTimeInterval = 0.028

    public init() {}

    /// Wakes the Taptic Engine so the next tap is delivered with no latency.
    public func prepare(enabled: Bool = true) {
        guard enabled else { return }
        keyImpact.prepare()
        specialImpact.prepare()
        selectionGenerator.prepare()
    }

    /// Character, space and backspace taps.
    public func keyTap(enabled: Bool) {
        guard enabled, allowTap() else { return }
        keyImpact.impactOccurred(intensity: 0.62)
        keyImpact.prepare()
    }

    /// Shift, return, globe, layer switches and other modifier keys.
    public func specialKeyTap(enabled: Bool) {
        guard enabled, allowTap() else { return }
        specialImpact.impactOccurred(intensity: 0.55)
        specialImpact.prepare()
    }

    /// Auto-repeat while a key (backspace) is held: subtle and rate-limited.
    public func repeatTick(enabled: Bool) {
        guard enabled else { return }
        let now = CACurrentMediaTime()
        guard now - lastRepeatTime >= 0.07 else { return }
        lastRepeatTime = now
        lastKeyTapTime = now
        keyImpact.impactOccurred(intensity: 0.35)
        keyImpact.prepare()
    }

    /// Mode changes, suggestion picks, category switches, cursor moves.
    public func modeSwitch(enabled: Bool) {
        guard enabled else { return }
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    public func aiSuccess(enabled: Bool) {
        guard enabled else { return }
        notificationGenerator.notificationOccurred(.success)
    }

    public func aiError(enabled: Bool) {
        guard enabled else { return }
        notificationGenerator.notificationOccurred(.error)
    }

    /// Call right before an AI request so its success/error feedback is delivered on time.
    public func prepareNotification(enabled: Bool) {
        guard enabled else { return }
        notificationGenerator.prepare()
    }

    private func allowTap() -> Bool {
        let now = CACurrentMediaTime()
        guard now - lastKeyTapTime >= minimumTapInterval else { return false }
        lastKeyTapTime = now
        return true
    }
}
