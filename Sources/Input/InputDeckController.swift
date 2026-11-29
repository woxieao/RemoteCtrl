import Foundation
import Observation

public enum InputDeckMode: String, Sendable {
    /// Default on Duo folded C-deck: 1:1 6-row physical laptop keyboard + 100% full-width trackpad & L/R buttons.
    case laptopDeck
    /// 100% full-deck precision trackpad + physical L/R mouse buttons.
    case fullTrackpad
    /// On-demand native iOS / third-party (Sogou/Apple) keyboard with UIKit inputAccessoryView.
    case systemKeyboard
}

/// Single source of truth controlling the lower input deck's three explicit modes.
@MainActor
@Observable
public final class InputDeckController {
    public private(set) var mode: InputDeckMode
    private var lastHardwareMode: InputDeckMode = .laptopDeck

    public init(initialMode: InputDeckMode = .laptopDeck) {
        self.mode = initialMode
        if initialMode != .systemKeyboard {
            self.lastHardwareMode = initialMode
        }
    }

    public var isSystemKeyboardActive: Bool {
        mode == .systemKeyboard
    }

    public func setMode(_ next: InputDeckMode) {
        guard mode != next else { return }
        if next != .systemKeyboard {
            lastHardwareMode = next
        }
        mode = next
        HapticFeedback.modeSwitch()
    }

    public func showLaptopDeck() {
        setMode(.laptopDeck)
    }

    public func showFullTrackpad() {
        setMode(.fullTrackpad)
    }

    public func showSystemKeyboard() {
        setMode(.systemKeyboard)
    }

    public func toggleSystemKeyboard() {
        if mode == .systemKeyboard {
            setMode(lastHardwareMode)
        } else {
            setMode(.systemKeyboard)
        }
    }

    /// Syncs state when the user dismisses the native iOS keyboard via system button or accessory ribbon.
    public func handleSystemKeyboardDismissed() {
        if mode == .systemKeyboard {
            mode = lastHardwareMode
        }
    }
}
