import Foundation
import Observation

/// Coordinates self-drawn hardware keyboard input and the native iOS keyboard + accessory strip,
/// delegating all modifier latch / hold / 360ms-lock transitions to `ModifierStateMachine`.
@MainActor
@Observable
public final class KeyboardController {
    public private(set) var activeOS: RemoteKeyboardOS
    public private(set) var layout: BaseKeyboardLayout
    public var activeLayer: KeyboardLayer = .primary
    public private(set) var densityMode: KeyboardDensityMode
    public private(set) var compactLayer: CompactKeyboardLayer = .alpha
    public private(set) var modifierPhases: [ModifierKey: ModifierPhase] = [:]
    public private(set) var capsLockIndicator: Bool = false

    private static let densityStorageKey = "decktop.keyboard.densityMode"

    private let clock: any DecktopClock
    private var modifiers: ModifierStateMachine
    private var engine: (any RemoteSessionEngine)?
    private var windowSwitcherOS: RemoteKeyboardOS?
    private var activeTargetKeys: [String: (key: LogicalKey, consumedLatched: [LogicalKey])] = [:]

    public init(os: RemoteKeyboardOS, clock: any DecktopClock = SystemClock()) {
        self.activeOS = os
        self.clock = clock
        self.modifiers = ModifierStateMachine(os: os)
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

    public func attach(engine: (any RemoteSessionEngine)?) {
        releaseAllKeys()
        self.engine = engine
    }

    public func setOS(_ os: RemoteKeyboardOS) {
        guard activeOS != os else { return }
        releaseAllActiveTargetKeys()
        apply(modifiers.setOS(os))
        activeOS = os
        layout = KeyboardLayoutFactory.make(for: os)
        activeLayer = .primary
        HapticFeedback.modeSwitch()
    }

    public func modifierPhase(for modifier: ModifierKey) -> ModifierPhase {
        modifierPhases[modifier] ?? .off
    }

    public var hasPendingModifierLockTimer: Bool {
        modifiers.hasPendingLockTimer
    }

    // MARK: - Unified Modifiers (Deck Touch + 360ms Tick + Force Press)

    public func modifierTouchDown(_ modifier: ModifierKey) {
        HapticFeedback.modifierTap()
        apply(modifiers.touchDown(modifier, now: clock.now))
    }

    public func modifierForcePress(_ modifier: ModifierKey) {
        apply(modifiers.forcePress(modifier))
    }

    /// Advances modifier lock timers; returns `true` when at least one modifier locked on this tick.
    @discardableResult
    public func tickModifiers() -> Bool {
        let effects = modifiers.tick(now: clock.now)
        guard !effects.isEmpty else { return false }
        apply(effects)
        return effects.contains {
            if case .phaseChanged(_, .locked, reason: .locked) = $0 { return true }
            return false
        }
    }

    public func modifierTouchUp(_ modifier: ModifierKey) {
        apply(modifiers.touchUp(modifier))
    }

    public func promotePendingModifiersForPointerAction() {
        apply(modifiers.pointerAction())
    }

    /// True while an interactive Alt+Tab / Cmd+Tab window switcher is currently held open.
    public var isWindowSwitcherActive: Bool {
        windowSwitcherOS != nil
    }

    /// True while Ctrl or Shift is active (touched, latched, holding, or locked) for direct upper-screen clicking.
    public var hasActivePointerModifier: Bool {
        modifiers.isActive(.ctrl) || modifiers.isActive(.shift)
    }

    private var isGraphicalSession: Bool {
        engine is any GraphicalDesktopEngine
    }

    /// Wraps any one-shot latched Ctrl/Shift around a direct upper-screen click, then clears the latch.
    public func performWithPointerModifiers(_ clickAction: () -> Void) {
        apply(modifiers.pointerAction())
        guard isGraphicalSession else {
            clickAction()
            return
        }
        let consumed = modifiers.consumeLatched([.ctrl, .shift])
        apply(consumed.effects)
        send(consumed.latchedKeys.map { .key($0, down: true) })
        clickAction()
        send(consumed.latchedKeys.reversed().map { .key($0, down: false) })
    }

    // MARK: - OS-Mapped Remote Shortcuts

    public func perform(_ shortcut: RemoteShortcut) {
        switch shortcut {
        case .windowSwitchBegin:
            guard isGraphicalSession else { return }
            closeWindowSwitcherIfNeeded()
            guard RemoteShortcut.windowSwitchModifier(for: activeOS) != nil else { return }
            windowSwitcherOS = activeOS
            send(shortcut.inputs(for: activeOS, heldModifiers: modifiers.wireHeldKeys))

        case .windowSwitchStep:
            guard isGraphicalSession, let switchOS = windowSwitcherOS else { return }
            send(shortcut.inputs(for: switchOS, heldModifiers: modifiers.wireHeldKeys))

        case .windowSwitchEnd:
            closeWindowSwitcherIfNeeded()

        case .quickWindowSwitch:
            guard isGraphicalSession else { return }
            closeWindowSwitcherIfNeeded()
            send(shortcut.inputs(for: activeOS, heldModifiers: modifiers.wireHeldKeys))

        case .taskView, .showDesktop:
            guard isGraphicalSession else { return }
            send(shortcut.inputs(for: activeOS, heldModifiers: modifiers.wireHeldKeys))

        case .paste, .copy, .undo, .spotlight,
             .terminalInterrupt, .terminalClear, .terminalEOF, .terminalSuspend:
            send(shortcut.inputs(for: activeOS, heldModifiers: modifiers.wireHeldKeys))
        }
    }

    private func closeWindowSwitcherIfNeeded() {
        guard let switchOS = windowSwitcherOS else { return }
        windowSwitcherOS = nil
        send(RemoteShortcut.windowSwitchEnd.inputs(for: switchOS, heldModifiers: modifiers.wireHeldKeys))
    }

    // MARK: - Hardware Keyboard Non-Modifier Keys

    public func physicalKeyDown(_ keyCap: KeyCap) {
        if keyCap.role == .layerSwitch {
            HapticFeedback.keyTap()
            if let target = keyCap.layerTarget {
                compactLayer = target
            }
            return
        }

        if keyCap.role == .capsLock {
            HapticFeedback.modifierTap()
            capsLockIndicator.toggle()
        }

        let consumption = modifiers.otherKeyPressed()
        apply(consumption.effects)

        guard let key = resolvedPhysicalKey(for: keyCap, fnActive: consumption.usedFn) else { return }

        var transientModifiers = consumption.latchedKeys
        if keyCap.requiresShift,
           !transientModifiers.contains(.leftShift),
           !modifiers.isWireHeld(.leftShift) {
            transientModifiers.append(.leftShift)
        }

        activeTargetKeys[keyCap.id] = (key: key, consumedLatched: transientModifiers)

        var inputs: [RemoteInput] = transientModifiers
            .filter { !modifiers.isWireHeld($0) }
            .map { .key($0, down: true) }
        inputs.append(.key(key, down: true))
        send(inputs)
    }

    public func physicalKeyRepeat(_ keyCap: KeyCap) {
        guard keyCap.repeatable, let active = activeTargetKeys[keyCap.id] else { return }
        send([.key(active.key, down: true)])
    }

    public func physicalKeyUp(_ keyCap: KeyCap) {
        guard let active = activeTargetKeys.removeValue(forKey: keyCap.id) else { return }
        var inputs: [RemoteInput] = [.key(active.key, down: false)]
        inputs += active.consumedLatched.reversed()
            .filter { !modifiers.isWireHeld($0) }
            .map { .key($0, down: false) }
        send(inputs)
    }

    private func resolvedPhysicalKey(for keyCap: KeyCap, fnActive: Bool) -> LogicalKey? {
        if fnActive, let fnKey = keyCap.fnKey {
            return fnKey
        }
        return keyCap.key
    }

    // MARK: - Native iOS Keyboard Accessory Bar & Text Commit

    public func pressKeyCap(_ keyCap: KeyCap) {
        HapticFeedback.keyTap()

        switch keyCap.role {
        case .fnToggle:
            activeLayer = (activeLayer == .primary) ? .fn : .primary
            HapticFeedback.modeSwitch()

        case .layerSwitch:
            if let target = keyCap.layerTarget {
                compactLayer = target
            }

        case .modifier:
            guard let mod = keyCap.modifier else { return }
            apply(modifiers.tap(mod))

        case .symbol, .character:
            guard let text = keyCap.text else { return }
            commitNativeText(text)

        case .action, .navigation, .capsLock:
            if keyCap.role == .capsLock {
                capsLockIndicator.toggle()
            }
            guard let key = keyCap.key else { return }
            let consumed = modifiers.consumeLatched()
            apply(consumed.effects)
            sendSingleKey(key, activeModifiers: consumed.latchedKeys)
        }
    }

    public func commitNativeText(_ text: String) {
        guard !text.isEmpty else { return }
        if modifiers.hasActiveNonShiftModifier, text.count == 1, let ch = text.first {
            let consumed = modifiers.consumeLatched()
            apply(consumed.effects)
            sendCharacterWithModifiers(ch, modifiers: consumed.latchedKeys)
        } else if modifiers.isActive(.shift), text.count == 1 {
            let consumed = modifiers.consumeLatched([.shift])
            apply(consumed.effects)
            send([.text(text.uppercased())])
        } else {
            send([.text(text)])
        }
    }

    public func sendBackspace() {
        let consumed = modifiers.consumeLatched()
        apply(consumed.effects)
        sendSingleKey(.backspace, activeModifiers: consumed.latchedKeys)
    }

    public func sendEnter() {
        let consumed = modifiers.consumeLatched()
        apply(consumed.effects)
        sendSingleKey(.enter, activeModifiers: consumed.latchedKeys)
    }

    public func triggerQuickAction(_ action: KeyboardQuickAction) {
        HapticFeedback.keyTap()
        perform(action.shortcut)
    }

    public func releaseAllKeys() {
        releaseAllActiveTargetKeys()
        apply(modifiers.releaseAll())
    }

    // MARK: - Private Effect & Engine Dispatch

    private func releaseAllActiveTargetKeys() {
        var inputs: [RemoteInput] = []
        for active in activeTargetKeys.values {
            inputs.append(.key(active.key, down: false))
            inputs += active.consumedLatched.reversed()
                .filter { !modifiers.isWireHeld($0) }
                .map { .key($0, down: false) }
        }
        if let switchOS = windowSwitcherOS {
            windowSwitcherOS = nil
            inputs += RemoteShortcut.windowSwitchEnd.inputs(for: switchOS, heldModifiers: modifiers.wireHeldKeys)
        }
        activeTargetKeys.removeAll()
        send(inputs)
    }

    private func apply(_ effects: [ModifierEffect]) {
        if modifierPhases != modifiers.phases {
            modifierPhases = modifiers.phases
        }
        guard !effects.isEmpty else { return }

        var wireInputs: [RemoteInput] = []
        for effect in effects {
            switch effect {
            case let .key(key, down):
                wireInputs.append(.key(key, down: down))
            case let .soloTap(key):
                wireInputs.append(.key(key, down: true))
                wireInputs.append(.key(key, down: false))
            case let .phaseChanged(_, _, reason):
                switch reason {
                case .forcePressedToHold:
                    HapticFeedback.modifierForcePress()
                case .locked:
                    HapticFeedback.modifierLocked()
                case .unlocked:
                    HapticFeedback.modifierUnlocked()
                case .holdReleased:
                    HapticFeedback.modifierHoldReleased()
                case .tapped, .promotedToHold, .consumed, .reset:
                    break
                }
            }
        }
        send(wireInputs)
    }

    private func send(_ inputs: [RemoteInput]) {
        guard !inputs.isEmpty else { return }
        engine?.send(inputs)
    }

    private func sendSingleKey(_ key: LogicalKey, activeModifiers: [LogicalKey]) {
        let transient = activeModifiers.filter { !modifiers.isWireHeld($0) }
        var inputs: [RemoteInput] = transient.map { .key($0, down: true) }
        inputs.append(.key(key, down: true))
        inputs.append(.key(key, down: false))
        inputs += transient.reversed().map { .key($0, down: false) }
        send(inputs)
    }

    private func sendCharacterWithModifiers(_ char: Character, modifiers transientModifiers: [LogicalKey]) {
        if let key = LogicalKey(character: char) {
            sendSingleKey(key, activeModifiers: transientModifiers)
            return
        }
        let transient = transientModifiers.filter { !self.modifiers.isWireHeld($0) }
        var inputs: [RemoteInput] = transient.map { .key($0, down: true) }
        inputs.append(.text(String(char)))
        inputs += transient.reversed().map { .key($0, down: false) }
        send(inputs)
    }
}
