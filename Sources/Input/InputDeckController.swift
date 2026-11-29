import Foundation
import Observation

public enum InputDeckMode: String, Sendable {
    case trackpad
    case keyboard
}

/// Dedicated state machine controlling transitions between full-screen trackpad and keyboard+companion deck.
@MainActor
@Observable
public final class InputDeckController {
    public private(set) var mode: InputDeckMode
    public var imeActive: Bool = false
    public var autoSwitchOnTextInput: Bool = true

    public init(initialMode: InputDeckMode = .trackpad) {
        self.mode = initialMode
    }

    public func showTrackpad() {
        imeActive = false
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

    public func toggleIME() {
        if mode != .keyboard {
            mode = .keyboard
        }
        imeActive.toggle()
        HapticFeedback.modeSwitch()
    }

    /// Automatically opens keyboard when user clicks a text input box (detected via remote I-Beam cursor).
    /// Deliberately does NOT auto-close keyboard on clicks inside companion trackpad so cursor edits aren't interrupted.
    public func handleShortLeftClick(pointerKind: DetectedPointerKind) {
        guard autoSwitchOnTextInput else { return }
        if pointerKind == .textIBeam && mode == .trackpad {
            mode = .keyboard
            HapticFeedback.modeSwitch()
            DiagnosticLog.shared.log(.info, category: "Deck", "检测到文本输入光标点击 -> 自动切入键盘模式")
        }
    }
}
