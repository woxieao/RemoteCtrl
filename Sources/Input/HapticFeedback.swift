import UIKit

/// Centralized semantic tactile feedback so views never scatter ad-hoc UIImpactFeedbackGenerator instances.
@MainActor
public enum HapticFeedback {
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    public static func prepareAll() {
        rigid.prepare()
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

    /// Subtle mechanical key tap.
    public static func keyTap() {
        light.impactOccurred(intensity: 0.50)
    }

    /// Switching console mode, layer, or pointer strategy.
    public static func modeSwitch() {
        selection.selectionChanged()
    }
}
