import Foundation
import Observation

public enum InputDeckMode: String, Sendable {
    /// Unified laptop C-deck: full-size physical keyboard that morphs seamlessly into a full-size
    /// laptop precision trackpad on glide/scroll/button-hold, anchored over physical L/R mouse buttons.
    case unifiedDeck
    /// On-demand native iOS / third-party (Sogou/Apple) keyboard with UIKit inputAccessoryView.
    case systemKeyboard
}

/// Single source of truth controlling the lower input deck mode and optional trackpad lock.
@MainActor
@Observable
public final class InputDeckController {
    public private(set) var mode: InputDeckMode
    /// When true inside `.unifiedDeck`, keeps the surface locked in pure laptop trackpad mode (0pt deadzone).
    public private(set) var isTrackpadLocked: Bool = false

    public init(initialMode: InputDeckMode = .unifiedDeck) {
        self.mode = initialMode
    }

    public var isSystemKeyboardActive: Bool {
        mode == .systemKeyboard
    }

    public func showUnifiedDeck(lockTrackpad: Bool = false) {
        let changed = (mode != .unifiedDeck) || (isTrackpadLocked != lockTrackpad)
        mode = .unifiedDeck
        isTrackpadLocked = lockTrackpad
        if changed {
            HapticFeedback.modeSwitch()
        }
    }

    public func toggleTrackpadLock() {
        if mode == .unifiedDeck && isTrackpadLocked {
            showUnifiedDeck(lockTrackpad: false)
        } else {
            showUnifiedDeck(lockTrackpad: true)
        }
    }

    public func showSystemKeyboard() {
        guard mode != .systemKeyboard else { return }
        mode = .systemKeyboard
        HapticFeedback.modeSwitch()
    }

    public func toggleSystemKeyboard() {
        if mode == .systemKeyboard {
            showUnifiedDeck(lockTrackpad: isTrackpadLocked)
        } else {
            showSystemKeyboard()
        }
    }

    /// Syncs state when the user dismisses the native iOS keyboard via system button or accessory ribbon.
    public func handleSystemKeyboardDismissed() {
        if mode == .systemKeyboard {
            mode = .unifiedDeck
        }
    }
}
