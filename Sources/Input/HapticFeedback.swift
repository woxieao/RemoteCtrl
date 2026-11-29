import UIKit

/// Centralized semantic tactile feedback so views never scatter ad-hoc UIImpactFeedbackGenerator instances.
@MainActor
public enum HapticFeedback {
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    public static func prepareAll() {
        rigid.prepare()
        heavy.prepare()
        soft.prepare()
        light.prepare()
        medium.prepare()
        selection.prepare()
    }

    /// Physical laptop mouse button press (crisp micro-switch feel).
    public static func mouseDown() {
        rigid.impactOccurred(intensity: 0.85)
        soft.prepare()
    }

    /// Physical laptop mouse button release (subtle rebound).
    public static func mouseUp() {
        soft.impactOccurred(intensity: 0.55)
        rigid.prepare()
    }

    /// Tap-to-click left button.
    public static func leftClick() {
        light.impactOccurred(intensity: 0.72)
    }

    /// Right-click confirmation.
    public static func rightClick() {
        medium.impactOccurred(intensity: 0.82)
    }

    /// Engaging drag (tap-and-hold grab or drag-lock toggle).
    public static func dragGrab() {
        medium.impactOccurred(intensity: 0.90)
    }

    /// Subtle tactile tap for accessory ribbon buttons.
    public static func keyTap() {
        light.impactOccurred(intensity: 0.42)
    }

    // MARK: - H1 Tiered Tactile Feedback for Hardware Keyboard Modifiers

    /// Initial touch on Ctrl / Alt / Win / Shift / Fn / Caps (clean light tap).
    public static func modifierTap() {
        light.impactOccurred(intensity: 0.48)
        rigid.prepare()
    }

    /// Crisp mechanical click-clack detent fired when long-pressing a modifier locks it.
    public static func modifierLocked() {
        rigid.impactOccurred(intensity: 0.95)
        heavy.prepare()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(55))
            heavy.impactOccurred(intensity: 0.65)
            soft.prepare()
        }
    }

    /// Clean spring rebound when tapping a locked modifier to unlock it.
    public static func modifierUnlocked() {
        soft.impactOccurred(intensity: 0.62)
    }

    /// Subtle spring rebound when releasing a two-hand simultaneously held modifier.
    public static func modifierHoldReleased() {
        soft.impactOccurred(intensity: 0.45)
    }

    /// Subtle confirmation when the unified keyboard surface morphs into precision trackpad mode.
    public static func trackpadMorph() {
        selection.selectionChanged()
    }

    /// Switching console mode, layout density, or pointer strategy.
    public static func modeSwitch() {
        selection.selectionChanged()
    }
}
