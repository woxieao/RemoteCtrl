import Foundation
import Observation

/// Manages both:
/// 1. Hardware-style laptop keyboard with unified modifier ergonomics:
///    - Tap modifier (Ctrl / Alt / Win / Shift / Fn): light haptic + blue sticky latch, auto-releases after the next key.
///    - Hold modifier (>= 240ms H1 rigid detent, or held while tapping other keys): bright white border + continuous hold
///      for multi-key combos (Alt+Tab+Tab, Ctrl+C then Ctrl+V), releasing on lift with soft rebound haptic.
///    - Second tap on latched Shift / Win: fires solo Shift (toggles Windows IME 中/英) or Win (Start Menu).
/// 2. Optional native iOS keyboard input + `inputAccessoryView` sticky modifier latches.
@MainActor
@Observable
public final class KeyboardController {
    public private(set) var activeOS: RemoteKeyboardOS
    public private(set) var layout: BaseKeyboardLayout
    public private(set) var density: KeyboardLayoutDensity = KeyboardLayoutDensity.loadSaved()
    public var activeLayer: KeyboardLayer = .primary
    public private(set) var modifierStates: [RemoteKeyDescriptor: ModifierLatchState] = [:]

    /// Hardware laptop keyboard runtime state (keyed by KeyCap.id for per-key visual state).
    public private(set) var hardwareModifierPhases: [String: HardwareModifierPhase] = [:]
    public private(set) var fnPhase: HardwareModifierPhase = .off
    public private(set) var capsLockIndicator: Bool = false

    private var engine: ActiveSessionEngine?

    // Tracks modifiers currently being touched (pending < 240ms vs continuous hold)
    private struct ActiveModifierTouch {
        let cap: KeyCap
        let wasLatchedBeforeTouch: Bool
        var promotedToHold: Bool = false
    }

    private var activeModifierTouches: [String: ActiveModifierTouch] = [:]
    private var latchedModifiers: [String: RemoteKeyDescriptor] = [:]
    private var heldWireModifiers: [String: RemoteKeyDescriptor] = [:]
    private var activeTargetKeys: [String: (descriptor: RemoteKeyDescriptor, consumedLatched: [RemoteKeyDescriptor])] = [:]

    public init(os: RemoteKeyboardOS) {
        self.activeOS = os
        self.layout = KeyboardLayoutFactory.make(for: os)
    }

    public var isFnActive: Bool {
        fnPhase.isActive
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

    public func setDensity(_ next: KeyboardLayoutDensity) {
        guard density != next else { return }
        releaseAllKeys()
        density = next
        next.save()
        HapticFeedback.modeSwitch()
    }

    public func toggleDensity() {
        setDensity(density == .compact ? .full : .compact)
    }

    public func hardwareModifierPhase(for cap: KeyCap) -> HardwareModifierPhase {
        if cap.role == .fnToggle {
            return fnPhase
        }
        return hardwareModifierPhases[cap.id] ?? .off
    }

    public func latchState(for descriptor: RemoteKeyDescriptor) -> ModifierLatchState {
        modifierStates[descriptor] ?? .off
    }

    // MARK: - Unified Hardware Keyboard Modifiers (Single-Tap Sticky + 240ms H1 Continuous Hold)

    public func hardwareModifierTouchDown(_ cap: KeyCap) {
        HapticFeedback.modifierTap()
        let wasLatched: Bool
        if cap.role == .fnToggle {
            wasLatched = (fnPhase == .latched)
            fnPhase = .latched
        } else {
            wasLatched = (latchedModifiers[cap.id] != nil)
            hardwareModifierPhases[cap.id] = .latched
        }
        activeModifierTouches[cap.id] = ActiveModifierTouch(cap: cap, wasLatchedBeforeTouch: wasLatched)
    }

    /// Called by the keyboard canvas after finger stays down for 240ms (H1 rigid detent).
    public func hardwareModifierHoldDetentReached(_ cap: KeyCap) {
        guard var touch = activeModifierTouches[cap.id], !touch.promotedToHold else { return }
        touch.promotedToHold = true
        activeModifierTouches[cap.id] = touch

        HapticFeedback.modifierHoldEngaged()
        engageContinuousHold(for: cap)
    }

    public func hardwareModifierTouchUp(_ cap: KeyCap) {
        guard let touch = activeModifierTouches.removeValue(forKey: cap.id) else { return }

        if touch.promotedToHold {
            // Release continuous hold on lift
            HapticFeedback.modifierHoldReleased()
            releaseContinuousHold(for: cap)
            return
        }

        // Quick tap (< 240ms and no other key pressed while finger was down)
        if cap.role == .fnToggle {
            if touch.wasLatchedBeforeTouch {
                fnPhase = .off
            } else {
                fnPhase = .latched
            }
            return
        }

        guard let desc = cap.descriptor else { return }
        if touch.wasLatchedBeforeTouch {
            latchedModifiers.removeValue(forKey: cap.id)
            hardwareModifierPhases.removeValue(forKey: cap.id)
            // Second tap on Shift or Win/Super fires a clean solo tap (Windows IME 中/英 toggle or Start Menu)
            if isSoloTapFriendlyModifier(desc) {
                sendSingleKey(desc, activeModifiers: [])
            }
        } else {
            latchedModifiers[cap.id] = desc
            hardwareModifierPhases[cap.id] = .latched
        }
    }

    private func engageContinuousHold(for cap: KeyCap) {
        if cap.role == .fnToggle {
            fnPhase = .holding
            return
        }
        guard let desc = cap.descriptor else { return }
        latchedModifiers.removeValue(forKey: cap.id)
        hardwareModifierPhases[cap.id] = .holding
        if heldWireModifiers[cap.id] == nil {
            heldWireModifiers[cap.id] = desc
            if case let .graphical(graph) = engine {
                graph.sendKey(desc, isDown: true)
            }
        }
    }

    private func releaseContinuousHold(for cap: KeyCap) {
        if cap.role == .fnToggle {
            fnPhase = .off
            return
        }
        hardwareModifierPhases.removeValue(forKey: cap.id)
        if let desc = heldWireModifiers.removeValue(forKey: cap.id) {
            if case let .graphical(graph) = engine {
                graph.sendKey(desc, isDown: false)
            }
        }
    }

    public func promotePendingModifiersForPointerAction() {
        promoteAllPendingModifierTouchesToHold()
    }

    private func promoteAllPendingModifierTouchesToHold() {
        for (id, var touch) in activeModifierTouches where !touch.promotedToHold {
            touch.promotedToHold = true
            activeModifierTouches[id] = touch
            engageContinuousHold(for: touch.cap)
        }
    }

    private func isSoloTapFriendlyModifier(_ desc: RemoteKeyDescriptor) -> Bool {
        desc == RemoteKeyboardPresets.leftShift
            || desc == RemoteKeyboardPresets.rightShift
            || desc == RemoteKeyboardPresets.leftWin
            || desc == RemoteKeyboardPresets.superKey
    }

    // MARK: - Hardware Keyboard Non-Modifier Keys (Real Scancodes)

    public func physicalKeyDown(_ keyCap: KeyCap) {
        if keyCap.role == .capsLock {
            HapticFeedback.modifierTap()
            capsLockIndicator.toggle()
        }

        // If the user is simultaneously holding a modifier with another finger (< 240ms), promote it immediately
        promoteAllPendingModifierTouchesToHold()

        let usedLatchedFn = (fnPhase == .latched)
        guard let desc = resolvedPhysicalDescriptor(for: keyCap) else { return }

        // Snapshot & consume all one-shot latched modifiers
        let consumedLatched = Array(latchedModifiers.values)
        if !latchedModifiers.isEmpty {
            for id in latchedModifiers.keys {
                hardwareModifierPhases.removeValue(forKey: id)
            }
            latchedModifiers.removeAll()
        }
        if usedLatchedFn {
            fnPhase = .off
        }

        activeTargetKeys[keyCap.id] = (descriptor: desc, consumedLatched: consumedLatched)

        switch engine {
        case let .graphical(graph):
            for mod in consumedLatched where !heldWireModifiers.values.contains(mod) {
                graph.sendKey(mod, isDown: true)
            }
            graph.sendKey(desc, isDown: true)

        case let .terminal(term):
            let combinedMods = Set(heldWireModifiers.values).union(consumedLatched)
            sendTerminalPhysicalKey(keyCap, descriptor: desc, modifiers: combinedMods, terminal: term)

        case nil:
            break
        }
    }

    public func physicalKeyRepeat(_ keyCap: KeyCap) {
        guard keyCap.repeatable, let active = activeTargetKeys[keyCap.id] else { return }
        switch engine {
        case let .graphical(graph):
            graph.sendKey(active.descriptor, isDown: true)
        case let .terminal(term):
            let combinedMods = Set(heldWireModifiers.values).union(active.consumedLatched)
            sendTerminalPhysicalKey(keyCap, descriptor: active.descriptor, modifiers: combinedMods, terminal: term)
        case nil:
            break
        }
    }

    public func physicalKeyUp(_ keyCap: KeyCap) {
        guard let active = activeTargetKeys.removeValue(forKey: keyCap.id) else { return }
        if case let .graphical(graph) = engine {
            graph.sendKey(active.descriptor, isDown: false)
            for mod in active.consumedLatched.reversed() where !heldWireModifiers.values.contains(mod) {
                graph.sendKey(mod, isDown: false)
            }
        }
    }

    private func resolvedPhysicalDescriptor(for keyCap: KeyCap) -> RemoteKeyDescriptor? {
        if fnPhase.isActive, let fnDesc = keyCap.fnDescriptor {
            return fnDesc
        }
        return keyCap.descriptor
    }

    private func sendTerminalPhysicalKey(
        _ keyCap: KeyCap,
        descriptor: RemoteKeyDescriptor,
        modifiers: Set<RemoteKeyDescriptor>,
        terminal: any TerminalSessionEngine
    ) {
        let ctrlHeld = modifiers.contains(RemoteKeyboardPresets.leftCtrl)
            || modifiers.contains(RemoteKeyboardPresets.rightCtrl)
        let altHeld = modifiers.contains(RemoteKeyboardPresets.leftAlt)
            || modifiers.contains(RemoteKeyboardPresets.rightAlt)
            || modifiers.contains(RemoteKeyboardPresets.leftOption)
            || modifiers.contains(RemoteKeyboardPresets.rightOption)
        let shiftHeld = modifiers.contains(RemoteKeyboardPresets.leftShift)
            || modifiers.contains(RemoteKeyboardPresets.rightShift)

        if keyCap.role == .character, !fnPhase.isActive, let base = keyCap.text?.first {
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

        terminal.sendKey(descriptor, modifiers: modifiers)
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
            for active in activeTargetKeys.values {
                graph.sendKey(active.descriptor, isDown: false)
                for mod in active.consumedLatched.reversed() {
                    graph.sendKey(mod, isDown: false)
                }
            }
            for desc in heldWireModifiers.values {
                graph.sendKey(desc, isDown: false)
            }
        }
        activeTargetKeys.removeAll()
        activeModifierTouches.removeAll()
        latchedModifiers.removeAll()
        heldWireModifiers.removeAll()
        hardwareModifierPhases.removeAll()
        fnPhase = .off
        modifierStates.removeAll()
    }

    // MARK: - Sticky Modifier State Machine (iOS System Keyboard Accessory Bar)

    private func handleModifierTap(_ descriptor: RemoteKeyDescriptor) {
        let current = modifierStates[descriptor] ?? .off
        switch current {
        case .off:
            modifierStates[descriptor] = .oneShot
        case .oneShot:
            if isSoloTapFriendlyModifier(descriptor) {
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
