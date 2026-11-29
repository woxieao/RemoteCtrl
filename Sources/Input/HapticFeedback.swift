import Foundation
import UIKit

public enum KeyboardHapticMode: String, CaseIterable, Sendable, Identifiable {
    case modifiersOnly
    case allKeys
    case off

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .modifiersOnly: "仅功能键震动"
        case .allKeys: "全键轻震"
        case .off: "关闭震动"
        }
    }

    private static let storageKey = "duordp.keyboard.haptic.mode"

    public static func loadSaved() -> KeyboardHapticMode {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let mode = KeyboardHapticMode(rawValue: raw) else {
            return .modifiersOnly
        }
        return mode
    }

    public func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.storageKey)
    }
}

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

    /// Subtle tactile tap for accessory buttons.
    public static func keyTap() {
        light.impactOccurred(intensity: 0.42)
    }

    /// Hardware laptop keyboard tactile feedback respecting user preference.
    public static func laptopKeyDown(isSpecial: Bool, mode: KeyboardHapticMode) {
        switch mode {
        case .off:
            return
        case .modifiersOnly:
            guard isSpecial else { return }
            rigid.impactOccurred(intensity: 0.48)
        case .allKeys:
            if isSpecial {
                rigid.impactOccurred(intensity: 0.48)
            } else {
                light.impactOccurred(intensity: 0.24)
            }
        }
    }

    /// Switching console mode, layer, or pointer strategy.
    public static func modeSwitch() {
        selection.selectionChanged()
    }
}
