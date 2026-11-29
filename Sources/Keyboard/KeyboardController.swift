import Foundation
import Observation

/// Manages both:
/// 1. Pure physical multi-touch laptop keyboard (`physicalKeyDown` / `physicalKeyUp` -> hardware RDP scancodes
///    that directly drive remote Windows Microsoft Pinyin / Sogou IME).
/// 2. Optional native iOS / third-party keyboard input + `inputAccessoryView` sticky modifier latches.
@MainActor
@Observable
public final class KeyboardController {
    public private(set) var activeOS: RemoteKeyboardOS
    public private(set) var layout: BaseKeyboardLayout
    public var activeLayer: KeyboardLayer = .primary
    public private(set) var modifierStates: [RemoteKeyDescriptor: ModifierLatchState] = [:]
    public private(set) var hapticMode: KeyboardHapticMode = KeyboardHapticMode.loadSaved()

    /// Physical laptop keyboard runtime state.
    public private(set) var isFnHeld: Bool = false
    public private(set) var capsLockIndicator: Bool = false

    private var engine: ActiveSessionEngine?
    private var activePhysicalDescriptors: [String: RemoteKeyDescriptor] = [:]
    private var activePhysicalModifiers: Set<RemoteKeyDescriptor> = []

    public init(os: RemoteKeyboardOS) {
        self.activeOS = os
        self.layout = KeyboardLayoutFactory.make(for: os)
    }

    public func attach(engine: ActiveSessionEngine?) {
        releaseAllKeys()
        self.engine = engine
    }

    public func setOS(_ os: RemoteKeyboardOS) {
        guard activeOS != os else { return }
        releaseAllKeys()
        activeOS = os
        layout = KeyboardLayoutFactory.make(for: os)
        activeLayer = .primary
        HapticFeedback.modeSwitch()
    }

    public func setHapticMode(_ mode: KeyboardHapticMode) {
        guard hapticMode != mode else { return }
        hapticMode = mode
        mode.save()
        HapticFeedback.laptopKeyDown(isSpecial: true, mode: mode)
    }

    public func latchState(for descriptor: RemoteKeyDescriptor) -> ModifierLatchState {
        modifierStates[descriptor] ?? .off
    }

    // MARK: - Pure Physical Multi-Touch Laptop Keyboard (Hardware DOWN / UP)

    public func physicalKeyDown(_ keyCap: KeyCap) {
        HapticFeedback.laptopKeyDown(isSpecial: keyCap.isTactileSpecial, mode: hapticMode)

        if keyCap.role == .fnToggle {
            isFnHeld = true
            return
        }

        if keyCap.role == .capsLock {
            capsLockIndicator.toggle()
        }

        guard let desc = resolvedPhysicalDescriptor(for: keyCap) else { return }
        activePhysicalDescriptors[keyCap.id] = desc
        if desc.isModifier {
            activePhysicalModifiers.insert(desc)
        }

        switch engine {
        case let .graphical(graph):
            graph.sendKey(desc, isDown: true)
        case let .terminal(term):
            if !desc.isModifier {
                sendTerminalPhysicalKey(keyCap, descriptor: desc, terminal: term)
            }
        case nil:
            break
        }
    }

    public func physicalKeyRepeat(_ keyCap: KeyCap) {
        guard keyCap.repeatable, let desc = activePhysicalDescriptors[keyCap.id] ?? resolvedPhysicalDescriptor(for: keyCap) else {
            return
        }
        switch engine {
        case let .graphical(graph):
            // Hardware key repeat sends repeated make (down) events while physically held
            graph.sendKey(desc, isDown: true)
        case let .terminal(term):
            sendTerminalPhysicalKey(keyCap, descriptor: desc, terminal: term)
        case nil:
            break
        }
    }

    public func physicalKeyUp(_ keyCap: KeyCap) {
        if keyCap.role == .fnToggle {
            isFnHeld = false
            return
        }

        let desc = activePhysicalDescriptors.removeValue(forKey: keyCap.id) ?? resolvedPhysicalDescriptor(for: keyCap)
        guard let desc else { return }
        if desc.isModifier {
            activePhysicalModifiers.remove(desc)
        }

        if case let .graphical(graph) = engine {
            graph.sendKey(desc, isDown: false)
        }
    }

    private func resolvedPhysicalDescriptor(for keyCap: KeyCap) -> RemoteKeyDescriptor? {
        if isFnHeld, let fnDesc = keyCap.fnDescriptor {
            return fnDesc
        }
        return keyCap.descriptor
    }

    private func sendTerminalPhysicalKey(_ keyCap: KeyCap, descriptor: RemoteKeyDescriptor, terminal: any TerminalSessionEngine) {
        let ctrlHeld = activePhysicalModifiers.contains(RemoteKeyboardPresets.leftCtrl)
            || activePhysicalModifiers.contains(RemoteKeyboardPresets.rightCtrl)
        let altHeld = activePhysicalModifiers.contains(RemoteKeyboardPresets.leftAlt)
            || activePhysicalModifiers.contains(RemoteKeyboardPresets.rightAlt)
            || activePhysicalModifiers.contains(RemoteKeyboardPresets.leftOption)
            || activePhysicalModifiers.contains(RemoteKeyboardPresets.rightOption)
        let shiftHeld = activePhysicalModifiers.contains(RemoteKeyboardPresets.leftShift)
            || activePhysicalModifiers.contains(RemoteKeyboardPresets.rightShift)

        if keyCap.role == .character, let base = keyCap.text?.first {
            if ctrlHeld, let scalar = base.lowercased().unicodeScalars.first,
               scalar.value >= 0x61 && scalar.value <= 0x7A {
                terminal.sendRawData(Data([UInt8(scalar.value - 0x60)]))
                return
            }
            let output: String
            if shiftHeld, let shifted = keyCap.shiftLabel {
                output = shifted
            } else if shiftHeld != capsLockIndicator, base.isLetter {
                output = base.uppercased()
            } else {
                output = String(base)
            }
            terminal.sendText(altHeld ? "\u{1B}\(output)" : output)
            return
        }

        terminal.sendKey(descriptor, modifiers: activePhysicalModifiers)
    }

    // MARK: - Native iOS Keyboard Accessory Bar & Text Commit

    public func pressKeyCap(_ keyCap: KeyCap) {
        HapticFeedback.keyTap()

        switch keyCap.role {
        case .fnToggle:
            activeLayer = (activeLayer == .primary) ? .fn : .primary
            HapticFeedback.modeSwitch()

        case .modifier:
            guard let desc = keyCap.descriptor else { return }
            handleModifierTap(desc)

        case .symbol, .character:
            guard let text = keyCap.text else { return }
            commitNativeText(text)

        case .action, .navigation, .capsLock:
            guard let desc = keyCap.descriptor else { return }
            sendSingleKey(desc, activeModifiers: activeAllModifiers())
            releaseOneShotModifiers()
        }
    }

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

    public func releaseAllKeys() {
        if case let .graphical(graph) = engine {
            for desc in activePhysicalDescriptors.values {
                graph.sendKey(desc, isDown: false)
            }
        }
        activePhysicalDescriptors.removeAll()
        activePhysicalModifiers.removeAll()
        isFnHeld = false
        modifierStates.removeAll()
    }

    // MARK: - Sticky Modifier State Machine (For iOS System Keyboard Accessory Bar Only)

    private func handleModifierTap(_ descriptor: RemoteKeyDescriptor) {
        let current = modifierStates[descriptor] ?? .off
        switch current {
        case .off:
            modifierStates[descriptor] = .oneShot
        case .oneShot:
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
