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
    public var activeLayer: KeyboardLayer = .primary
    public private(set) var densityMode: KeyboardDensityMode
    public private(set) var compactLayer: CompactKeyboardLayer = .alpha
    public private(set) var modifierStates: [RemoteKeyDescriptor: ModifierLatchState] = [:]

    private static let densityStorageKey = "decktop.keyboard.densityMode"

    /// Hardware laptop keyboard runtime state (keyed by KeyCap.id for per-key visual state).
    public private(set) var hardwareModifierPhases: [String: HardwareModifierPhase] = [:]
    public private(set) var fnPhase: HardwareModifierPhase = .off
    public private(set) var capsLockIndicator: Bool = false

    private var engine: ActiveSessionEngine?

    // Tracks modifiers currently being touched (pending < 360ms vs simultaneous hold vs long-press lock)
    private struct ActiveModifierTouch {
        let cap: KeyCap
        let wasLatchedBeforeTouch: Bool
        let wasLockedBeforeTouch: Bool
        var promotedToHold: Bool = false
        var promotedToLock: Bool = false
    }

    private var activeModifierTouches: [String: ActiveModifierTouch] = [:]
    private var latchedModifiers: [String: RemoteKeyDescriptor] = [:]
    private var lockedModifiers: [String: RemoteKeyDescriptor] = [:]
    private var heldWireModifiers: [String: RemoteKeyDescriptor] = [:]
    private var gestureHeldModifier: RemoteKeyDescriptor?
    private var activeTargetKeys: [String: (descriptor: RemoteKeyDescriptor, consumedLatched: [RemoteKeyDescriptor])] = [:]

    public init(os: RemoteKeyboardOS) {
        self.activeOS = os
        self.layout = KeyboardLayoutFactory.make(for: os)
        if let saved = UserDefaults.standard.string(forKey: Self.densityStorageKey),
           let parsed = KeyboardDensityMode(rawValue: saved) {
            self.densityMode = parsed
        } else {
            self.densityMode = .full65
        }
    }

    public func currentRows() -> [KeyboardRow] {
        switch densityMode {
        case .full65:
            return layout.makeRows()
        case .compactPhone:
            return layout.makeCompactPhoneRows(layer: compactLayer)
        }
    }

    public func setDensityMode(_ mode: KeyboardDensityMode) {
        guard densityMode != mode else { return }
        releaseAllKeys()
        densityMode = mode
        compactLayer = .alpha
        UserDefaults.standard.set(mode.rawValue, forKey: Self.densityStorageKey)
        HapticFeedback.modeSwitch()
    }

    public func toggleDensityMode() {
        setDensityMode(densityMode == .full65 ? .compactPhone : .full65)
    }

    public var isFnActive: Bool {
        fnPhase.isActive
    }

    public var isHardwareShiftActive: Bool {
        hardwareModifierPhases.contains { key, phase in
            phase.isActive && key.localizedCaseInsensitiveContains("shift")
        }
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

    public func hardwareModifierPhase(for cap: KeyCap) -> HardwareModifierPhase {
        if cap.role == .fnToggle {
            return fnPhase
        }
        return hardwareModifierPhases[cap.id] ?? .off
    }

    public func latchState(for descriptor: RemoteKeyDescriptor) -> ModifierLatchState {
        modifierStates[descriptor] ?? .off
    }

    // MARK: - Unified Hardware Keyboard Modifiers (Tap Sticky + Simultaneous Hold + 360ms Long-Press Lock)

    public func hardwareModifierTouchDown(_ cap: KeyCap) {
        HapticFeedback.modifierTap()
        let wasLatched: Bool
        let wasLocked: Bool
        if cap.role == .fnToggle {
            wasLatched = (fnPhase == .latched)
            wasLocked = (fnPhase == .locked)
            if !wasLocked {
                fnPhase = .latched
            }
        } else {
            wasLatched = (latchedModifiers[cap.id] != nil)
            wasLocked = (lockedModifiers[cap.id] != nil)
            if !wasLocked {
                hardwareModifierPhases[cap.id] = .latched
            }
        }
        activeModifierTouches[cap.id] = ActiveModifierTouch(
            cap: cap,
            wasLatchedBeforeTouch: wasLatched,
            wasLockedBeforeTouch: wasLocked
        )
    }

    /// Called by the keyboard surface when firm press (contact area surge / force) accelerates modifier into immediate hold.
    public func hardwareModifierForcePressTriggered(_ cap: KeyCap) {
        guard var touch = activeModifierTouches[cap.id],
              !touch.promotedToHold,
              !touch.promotedToLock,
              !touch.wasLockedBeforeTouch else { return }
        touch.promotedToHold = true
        activeModifierTouches[cap.id] = touch

        HapticFeedback.modifierForcePress()
        engageContinuousHold(for: cap)
    }

    /// Called by the keyboard canvas after finger holds a modifier still for 360ms without pressing another key -> Lock!
    public func hardwareModifierLockDetentReached(_ cap: KeyCap) {
        guard var touch = activeModifierTouches[cap.id],
              !touch.promotedToHold,
              !touch.promotedToLock,
              !touch.wasLockedBeforeTouch else { return }
        touch.promotedToLock = true
        activeModifierTouches[cap.id] = touch

        HapticFeedback.modifierLocked()
        engageLock(for: cap)
    }

    public func hardwareModifierTouchUp(_ cap: KeyCap) {
        guard let touch = activeModifierTouches.removeValue(forKey: cap.id) else { return }

        // Just locked on this long press -> remain locked after finger lifts
        if touch.promotedToLock {
            return
        }

        // Tapping an already-locked modifier unlocks it cleanly
        if touch.wasLockedBeforeTouch {
            HapticFeedback.modifierUnlocked()
            releaseLock(for: cap)
            return
        }

        // Simultaneous two-hand hold (user tapped another key or scrolled while holding < 360ms) -> release on lift
        if touch.promotedToHold {
            HapticFeedback.modifierHoldReleased()
            releaseContinuousHold(for: cap)
            return
        }

        // Quick tap (< 360ms and no other key pressed while finger was down)
        if cap.role == .fnToggle {
            fnPhase = touch.wasLatchedBeforeTouch ? .off : .latched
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

    private func engageLock(for cap: KeyCap) {
        if cap.role == .fnToggle {
            fnPhase = .locked
            return
        }
        guard let desc = cap.descriptor else { return }
        latchedModifiers.removeValue(forKey: cap.id)
        lockedModifiers[cap.id] = desc
        hardwareModifierPhases[cap.id] = .locked
        if heldWireModifiers[cap.id] == nil {
            heldWireModifiers[cap.id] = desc
            if case let .graphical(graph) = engine {
                graph.sendKey(desc, isDown: true)
            }
        }
    }

    private func releaseLock(for cap: KeyCap) {
        if cap.role == .fnToggle {
            fnPhase = .off
            return
        }
        lockedModifiers.removeValue(forKey: cap.id)
        hardwareModifierPhases.removeValue(forKey: cap.id)
        if let desc = heldWireModifiers.removeValue(forKey: cap.id) {
            if case let .graphical(graph) = engine {
                graph.sendKey(desc, isDown: false)
            }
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

    /// True while an interactive Alt+Tab / Cmd+Tab window switcher is currently held open.
    public var isWindowSwitcherActive: Bool {
        gestureHeldModifier != nil
    }

    /// True while Ctrl or Shift is actively touched, latched, or locked on the hardware deck for direct upper-screen clicking.
    public var hasActivePointerModifier: Bool {
        let isCtrlOrShift: (String) -> Bool = { id in
            let lower = id.lowercased()
            return lower.contains("ctrl") || lower.contains("shift")
        }
        return activeModifierTouches.keys.contains(where: isCtrlOrShift)
            || latchedModifiers.keys.contains(where: isCtrlOrShift)
            || lockedModifiers.keys.contains(where: isCtrlOrShift)
    }

    /// Fires a single-shot Alt+Tab (or Cmd+Tab on macOS) to instantly toggle to the previous window.
    public func triggerQuickWindowSwitch() {
        guard case let .graphical(graph) = engine else { return }
        endGestureHeldModifier()
        let mod: RemoteKeyDescriptor = (activeOS == .macOS)
            ? RemoteKeyboardPresets.leftCmd
            : RemoteKeyboardPresets.leftAlt
        graph.sendKey(mod, isDown: true)
        graph.sendKey(RemoteKeyboardPresets.tab, isDown: true)
        graph.sendKey(RemoteKeyboardPresets.tab, isDown: false)
        graph.sendKey(mod, isDown: false)
    }

    /// Sends wire-down for any one-shot latched Ctrl/Shift around a direct upper-screen click, then clears the one-shot latch.
    public func performWithPointerModifiers(_ clickAction: () -> Void) {
        promoteAllPendingModifierTouchesToHold()
        guard case let .graphical(graph) = engine else {
            clickAction()
            return
        }
        var transientLatched: [(id: String, desc: RemoteKeyDescriptor)] = []
        for (id, desc) in latchedModifiers {
            let lower = id.lowercased()
            if (lower.contains("ctrl") || lower.contains("shift")) && heldWireModifiers[id] == nil {
                graph.sendKey(desc, isDown: true)
                transientLatched.append((id, desc))
            }
        }
        clickAction()
        for item in transientLatched {
            graph.sendKey(item.desc, isDown: false)
            latchedModifiers.removeValue(forKey: item.id)
            hardwareModifierPhases.removeValue(forKey: item.id)
        }
    }

    // MARK: - Laptop Precision Trackpad Multi-Finger Gestures

    /// Three-finger horizontal swipe begins an interactive Alt+Tab (Windows/Linux) or Cmd+Tab (macOS) switcher.
    public func beginTrackpadWindowSwitch(forward: Bool) {
        guard case let .graphical(graph) = engine else { return }
        endGestureHeldModifier()
        let mod: RemoteKeyDescriptor = (activeOS == .macOS)
            ? RemoteKeyboardPresets.leftCmd
            : RemoteKeyboardPresets.leftAlt
        if !heldWireModifiers.values.contains(mod) {
            graph.sendKey(mod, isDown: true)
        }
        gestureHeldModifier = mod
        stepTrackpadWindowSwitch(forward: forward)
    }

    public func stepTrackpadWindowSwitch(forward: Bool) {
        guard case let .graphical(graph) = engine else { return }
        if forward {
            graph.sendKey(RemoteKeyboardPresets.tab, isDown: true)
            graph.sendKey(RemoteKeyboardPresets.tab, isDown: false)
        } else {
            graph.sendKey(RemoteKeyboardPresets.leftShift, isDown: true)
            graph.sendKey(RemoteKeyboardPresets.tab, isDown: true)
            graph.sendKey(RemoteKeyboardPresets.tab, isDown: false)
            graph.sendKey(RemoteKeyboardPresets.leftShift, isDown: false)
        }
    }

    public func endTrackpadWindowSwitch() {
        endGestureHeldModifier()
    }

    /// Three-finger swipe UP -> Windows Task View (Win+Tab) / macOS Mission Control (Ctrl+Up) / Linux Overview.
    public func triggerTrackpadMissionControl() {
        switch activeOS {
        case .windows:
            sendSingleKey(RemoteKeyboardPresets.tab, activeModifiers: [RemoteKeyboardPresets.leftWin])
        case .macOS:
            sendSingleKey(RemoteKeyboardPresets.up, activeModifiers: [RemoteKeyboardPresets.leftCtrl])
        case .linux:
            sendSingleKey(RemoteKeyboardPresets.superKey, activeModifiers: [])
        case .terminal:
            break
        }
    }

    /// Three-finger swipe DOWN -> Windows Show Desktop (Win+D) / macOS App Exposé (Ctrl+Down) / Linux Show Desktop.
    public func triggerTrackpadShowDesktop() {
        switch activeOS {
        case .windows:
            sendCharacterWithModifiers("d", modifiers: [RemoteKeyboardPresets.leftWin])
        case .macOS:
            sendSingleKey(RemoteKeyboardPresets.down, activeModifiers: [RemoteKeyboardPresets.leftCtrl])
        case .linux:
            sendCharacterWithModifiers("d", modifiers: [RemoteKeyboardPresets.superKey])
        case .terminal:
            break
        }
    }

    private func endGestureHeldModifier() {
        guard let mod = gestureHeldModifier else { return }
        gestureHeldModifier = nil
        if case let .graphical(graph) = engine, !heldWireModifiers.values.contains(mod) {
            graph.sendKey(mod, isDown: false)
        }
    }

    private func promoteAllPendingModifierTouchesToHold() {
        for (id, var touch) in activeModifierTouches
            where !touch.promotedToHold && !touch.promotedToLock && !touch.wasLockedBeforeTouch
        {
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
        if keyCap.role == .layerSwitch {
            HapticFeedback.keyTap()
            switch keyCap.id {
            case "k-layer-123": compactLayer = .numeric
            case "k-layer-sym": compactLayer = .symbols
            default: compactLayer = .alpha
            }
            return
        }

        if keyCap.role == .capsLock {
            HapticFeedback.modifierTap()
            capsLockIndicator.toggle()
        }

        // If the user is simultaneously holding a modifier with another finger (< 240ms), promote it immediately
        promoteAllPendingModifierTouchesToHold()

        let fnWasActive = fnPhase.isActive
        let usedLatchedFn = (fnPhase == .latched)
        guard let desc = resolvedPhysicalDescriptor(for: keyCap) else { return }

        // Snapshot & consume all one-shot latched modifiers (locked & held modifiers stay active)
        var consumedLatched = Array(latchedModifiers.values)
        if keyCap.requiresShift && !consumedLatched.contains(RemoteKeyboardPresets.leftShift) {
            consumedLatched.append(RemoteKeyboardPresets.leftShift)
        }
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
            sendTerminalPhysicalKey(keyCap, descriptor: desc, modifiers: combinedMods, fnActive: fnWasActive, terminal: term)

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
            let isFnResolved = (keyCap.fnDescriptor != nil && active.descriptor == keyCap.fnDescriptor)
            sendTerminalPhysicalKey(keyCap, descriptor: active.descriptor, modifiers: combinedMods, fnActive: isFnResolved, terminal: term)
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
        fnActive: Bool,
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

        if keyCap.role == .character, !fnActive, let base = keyCap.text?.first {
            if keyCap.requiresShift, let text = keyCap.text {
                terminal.sendText(altHeld ? "\u{1B}\(text)" : text)
                return
            }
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

        case .layerSwitch:
            switch keyCap.id {
            case "k-layer-123": compactLayer = .numeric
            case "k-layer-sym": compactLayer = .symbols
            default: compactLayer = .alpha
            }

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
            if let gestureMod = gestureHeldModifier, !heldWireModifiers.values.contains(gestureMod) {
                graph.sendKey(gestureMod, isDown: false)
            }
        }
        gestureHeldModifier = nil
        activeTargetKeys.removeAll()
        activeModifierTouches.removeAll()
        latchedModifiers.removeAll()
        lockedModifiers.removeAll()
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
