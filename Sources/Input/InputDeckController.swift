import Foundation
import Observation

public enum InputDeckMode: String, Sendable {
    case trackpad
    case keyboard
}

/// Single source of truth controlling full-screen trackpad mode vs native iOS keyboard + top mini-trackpad mode.
@MainActor
@Observable
public final class InputDeckController {
    public private(set) var mode: InputDeckMode
    public var autoSwitchOnTextInput: Bool = true

    public init(initialMode: InputDeckMode = .trackpad) {
        self.mode = initialMode
    }

    public var isNativeKeyboardActive: Bool {
        mode == .keyboard
    }

    public func showTrackpad() {
        guard mode != .trackpad else { return }
        mode = .trackpad
        HapticFeedback.modeSwitch()
    }

    public func showKeyboard() {
        guard mode != .keyboard else { return }
        mode = .keyboard
        HapticFeedback.modeSwitch()
    }

    public func toggleMode() {
        if mode == .trackpad {
            showKeyboard()
        } else {
            showTrackpad()
        }
    }

    /// Syncs state when the user dismisses the native iOS keyboard via the system dismiss button.
    public func handleNativeKeyboardDismissed() {
        if mode == .keyboard {
            mode = .trackpad
        }
    }

    /// Automatically summons the user's native iOS/Sogou keyboard when clicking an I-Beam text input box.
    public func handleShortLeftClick(pointerKind: DetectedPointerKind) {
        guard autoSwitchOnTextInput else { return }
        if pointerKind == .textIBeam && mode == .trackpad {
            mode = .keyboard
            HapticFeedback.modeSwitch()
            DiagnosticLog.shared.log(.info, category: "Deck", "检测到 I-Beam 输入框点击 -> 自动唤起原生键盘")
        }
    }
}
