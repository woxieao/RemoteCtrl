import Foundation
import Observation

/// Manages active OS keyboard mapping, sticky modifier latches (for combining with native iOS/Sogou input),
/// and dispatch to the active `RemoteSessionEngine`.
@MainActor
@Observable
public final class KeyboardController {
    public private(set) var activeOS: RemoteKeyboardOS
    public private(set) var layout: BaseKeyboardLayout
    public var activeLayer: KeyboardLayer = .primary
    public private(set) var modifierStates: [RemoteKeyDescriptor: ModifierLatchState] = [:]

    private var engine: ActiveSessionEngine?

    public init(os: RemoteKeyboardOS) {
        self.activeOS = os
        self.layout = KeyboardLayoutFactory.make(for: os)
    }

    public func attach(engine: ActiveSessionEngine?) {
        releaseAllModifiers()
        self.engine = engine
    }

    public func setOS(_ os: RemoteKeyboardOS) {
        guard activeOS != os else { return }
        releaseAllModifiers()
        activeOS = os
        layout = KeyboardLayoutFactory.make(for: os)
        activeLayer = .primary
        HapticFeedback.modeSwitch()
    }

    public func latchState(for descriptor: RemoteKeyDescriptor) -> ModifierLatchState {
        modifierStates[descriptor] ?? .off
    }

    public func pressKeyCap(_ keyCap: KeyCap) {
        HapticFeedback.keyTap()

        switch keyCap.role {
        case .fnToggle:
            activeLayer = (activeLayer == .primary) ? .fn : .primary
            HapticFeedback.modeSwitch()

        case .modifier:
            guard let desc = keyCap.descriptor else { return }
            handleModifierTap(desc)

        case .symbol:
            guard let text = keyCap.text else { return }
            commitNativeText(text)

        case .action, .navigation:
            guard let desc = keyCap.descriptor else { return }
            sendSingleKey(desc, activeModifiers: activeAllModifiers())
            releaseOneShotModifiers()
        }
    }

    /// Commits text typed on the native iOS / third-party (Sogou/Apple) keyboard.
    /// When a sticky modifier like Ctrl / Win / Cmd / Alt is latched, single ASCII chars become true OS shortcuts.
    public func commitNativeText(_ text: String) {
        guard !text.isEmpty else { return }
        let nonShiftMods = activeNonShiftModifiers()
        if !nonShiftMods.isEmpty, text.count == 1, let ch = text.first {
            sendCharacterWithModifiers(ch, modifiers: activeAllModifiers())
            releaseOneShotModifiers()
        } else if activeAllModifiers().contains(RemoteKeyboardPresets.leftShift), text.count == 1 {
            sendPlainText(text.uppercased())
            releaseOneShotModifiers()
        } else {
            sendPlainText(text)
        }
    }

    public func sendBackspace() {
        sendSingleKey(RemoteKeyboardPresets.backspace, activeModifiers: activeAllModifiers())
        releaseOneShotModifiers()
    }

    public func sendEnter() {
        sendSingleKey(RemoteKeyboardPresets.enter, activeModifiers: activeAllModifiers())
        releaseOneShotModifiers()
    }

    public func triggerQuickAction(_ action: KeyboardQuickAction) {
        HapticFeedback.keyTap()
        guard let engine else { return }
        if case let .terminal(term) = engine, let byte = action.terminalByte {
            term.sendRawData(Data([byte]))
            return
        }
        if let key = action.key {
            sendSingleKey(key, activeModifiers: action.modifiers)
        } else if let ch = action.asciiChar {
            sendCharacterWithModifiers(ch, modifiers: action.modifiers)
        }
    }

    public func releaseAllModifiers() {
        modifierStates.removeAll()
    }

    // MARK: - Sticky Modifier State Machine

    private func handleModifierTap(_ descriptor: RemoteKeyDescriptor) {
        let current = modifierStates[descriptor] ?? .off
        switch current {
        case .off:
            modifierStates[descriptor] = .oneShot
        case .oneShot:
            // Second tap on Win / Super fires a solo tap (opens Start Menu / launcher)
            if descriptor == RemoteKeyboardPresets.leftWin || descriptor == RemoteKeyboardPresets.superKey {
                modifierStates.removeValue(forKey: descriptor)
                sendSingleKey(descriptor, activeModifiers: [])
            } else {
                modifierStates[descriptor] = .locked
            }
        case .locked:
            modifierStates.removeValue(forKey: descriptor)
        }
    }

    private func activeAllModifiers() -> [RemoteKeyDescriptor] {
        modifierStates.compactMap { $0.value.isActive ? $0.key : nil }
    }

    private func activeNonShiftModifiers() -> [RemoteKeyDescriptor] {
        activeAllModifiers().filter { $0 != RemoteKeyboardPresets.leftShift }
    }

    private func releaseOneShotModifiers() {
        for (key, state) in modifierStates where state == .oneShot {
            modifierStates.removeValue(forKey: key)
        }
    }

    // MARK: - Engine Dispatch

    private func sendPlainText(_ text: String) {
        guard let engine else { return }
        switch engine {
        case let .graphical(graph):
            graph.sendText(text)
        case let .terminal(term):
            term.sendText(text)
        }
    }

    private func sendSingleKey(_ key: RemoteKeyDescriptor, activeModifiers: [RemoteKeyDescriptor]) {
        guard let engine else { return }
        switch engine {
        case let .graphical(graph):
            for mod in activeModifiers { graph.sendKey(mod, isDown: true) }
            graph.sendKey(key, isDown: true)
            graph.sendKey(key, isDown: false)
            for mod in activeModifiers.reversed() { graph.sendKey(mod, isDown: false) }
        case let .terminal(term):
            term.sendKey(key, modifiers: Set(activeModifiers))
        }
    }

    private func sendCharacterWithModifiers(_ char: Character, modifiers: [RemoteKeyDescriptor]) {
        guard let engine else { return }
        switch engine {
        case let .graphical(graph):
            if modifiers.count == 1, let singleMod = modifiers.first {
                graph.sendCombo(modifier: singleMod, asciiChar: char)
                return
            }
            for mod in modifiers { graph.sendKey(mod, isDown: true) }
            if let sc = RemoteKeyboardPresets.rdpScancode(forASCII: char) {
                let keySym = char.unicodeScalars.first.map { UInt32($0.value) } ?? 0
                let synth = RemoteKeyDescriptor(label: String(char), rdpScancode: sc, x11KeySym: keySym)
                graph.sendKey(synth, isDown: true)
                graph.sendKey(synth, isDown: false)
            } else {
                graph.sendText(String(char))
            }
            for mod in modifiers.reversed() { graph.sendKey(mod, isDown: false) }

        case let .terminal(term):
            if modifiers.contains(RemoteKeyboardPresets.leftCtrl),
               let scalar = char.lowercased().unicodeScalars.first,
               scalar.value >= 0x61 && scalar.value <= 0x7A {
                let ctrlByte = UInt8(scalar.value - 0x60)
                term.sendRawData(Data([ctrlByte]))
            } else if modifiers.contains(RemoteKeyboardPresets.leftAlt) {
                term.sendText("\u{1B}\(char)")
            } else {
                term.sendText(String(char))
            }
        }
    }
}
