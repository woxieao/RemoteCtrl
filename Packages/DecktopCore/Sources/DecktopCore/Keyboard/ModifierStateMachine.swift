import Foundation

/// Unified visual and behavioral phase of a modifier key across both keyboard surfaces.
public enum ModifierPhase: Hashable, Sendable {
    case off
    /// One-shot sticky latch: armed for the next key press, then cleared automatically.
    case latched
    /// Active continuous hold while the user presses another key or performs a pointer action.
    case holding
    /// Locked active until tapped again (via 360ms long-press on deck or double-tap on accessory strip).
    case locked

    public var isActive: Bool { self != .off }
}

public enum ModifierTransitionReason: Hashable, Sendable {
    case tapped
    case promotedToHold
    case forcePressedToHold
    case locked
    case unlocked
    case holdReleased
    case consumed
    case reset
}

public enum ModifierEffect: Hashable, Sendable {
    case key(LogicalKey, down: Bool)
    case soloTap(LogicalKey)
    case phaseChanged(ModifierKey, ModifierPhase, reason: ModifierTransitionReason)
}

public struct ModifierConsumption: Hashable, Sendable {
    public let effects: [ModifierEffect]
    /// One-shot latched wire modifiers consumed by this action (not already wire-held).
    public let latchedKeys: [LogicalKey]
    /// True if `Fn` was active (latched, holding, or locked) when the key press occurred.
    public let usedFn: Bool

    public init(effects: [ModifierEffect], latchedKeys: [LogicalKey], usedFn: Bool) {
        self.effects = effects
        self.latchedKeys = latchedKeys
        self.usedFn = usedFn
    }
}

/// Pure modifier state machine shared by the self-drawn keyboard deck and the iOS keyboard accessory bar.
public struct ModifierStateMachine: Sendable {
    private struct ActiveTouch: Sendable {
        let touchDownTime: TimeInterval
        let wasLatchedBeforeTouch: Bool
        let wasLockedBeforeTouch: Bool
        var promotedToHold: Bool = false
        var promotedToLock: Bool = false
    }

    public private(set) var os: RemoteKeyboardOS
    public let lockDuration: TimeInterval
    public private(set) var phases: [ModifierKey: ModifierPhase] = [:]

    private var wireHeld: Set<ModifierKey> = []
    private var activeTouches: [ModifierKey: ActiveTouch] = [:]

    public init(
        os: RemoteKeyboardOS = .windows,
        lockDuration: TimeInterval = InteractionTuning.Modifier.lockHoldDurationSec
    ) {
        self.os = os
        self.lockDuration = lockDuration
    }

    public func phase(for modifier: ModifierKey) -> ModifierPhase {
        phases[modifier] ?? .off
    }

    public func isActive(_ modifier: ModifierKey) -> Bool {
        phase(for: modifier).isActive
    }

    public func isWireHeld(_ key: LogicalKey) -> Bool {
        wireHeld.contains { $0.logicalKey(for: os) == key }
    }

    public var wireHeldKeys: Set<LogicalKey> {
        Set(wireHeld.compactMap { $0.logicalKey(for: os) })
    }

    public var hasPendingLockTimer: Bool {
        activeTouches.values.contains {
            !$0.promotedToHold && !$0.promotedToLock && !$0.wasLockedBeforeTouch
        }
    }

    public var hasActiveNonShiftModifier: Bool {
        ModifierKey.allCases.contains { mod in
            mod != .shift && mod != .fn && isActive(mod)
        }
    }

    // MARK: - Touch Lifecycle (Hardware Deck)

    public mutating func touchDown(_ modifier: ModifierKey, now: TimeInterval) -> [ModifierEffect] {
        guard activeTouches[modifier] == nil else { return [] }
        let current = phase(for: modifier)
        let wasLatched = (current == .latched)
        let wasLocked = (current == .locked)

        activeTouches[modifier] = ActiveTouch(
            touchDownTime: now,
            wasLatchedBeforeTouch: wasLatched,
            wasLockedBeforeTouch: wasLocked
        )

        if !wasLocked && current != .latched {
            phases[modifier] = .latched
            return [.phaseChanged(modifier, .latched, reason: .tapped)]
        }
        return []
    }

    public mutating func forcePress(_ modifier: ModifierKey) -> [ModifierEffect] {
        guard var touch = activeTouches[modifier],
              !touch.promotedToHold,
              !touch.promotedToLock,
              !touch.wasLockedBeforeTouch else { return [] }
        touch.promotedToHold = true
        activeTouches[modifier] = touch
        return enterWireState(modifier, target: .holding, reason: .forcePressedToHold)
    }

    public mutating func tick(now: TimeInterval) -> [ModifierEffect] {
        var effects: [ModifierEffect] = []
        for modifier in ModifierKey.allCases {
            guard var touch = activeTouches[modifier],
                  !touch.promotedToHold,
                  !touch.promotedToLock,
                  !touch.wasLockedBeforeTouch,
                  now - touch.touchDownTime >= lockDuration - 1e-6 else { continue }
            touch.promotedToLock = true
            activeTouches[modifier] = touch
            effects += enterWireState(modifier, target: .locked, reason: .locked)
        }
        return effects
    }

    public mutating func touchUp(_ modifier: ModifierKey) -> [ModifierEffect] {
        guard let touch = activeTouches.removeValue(forKey: modifier) else { return [] }

        if touch.promotedToLock {
            return []
        }
        if touch.wasLockedBeforeTouch {
            return exitWireState(modifier, reason: .unlocked)
        }
        if touch.promotedToHold {
            return exitWireState(modifier, reason: .holdReleased)
        }

        if touch.wasLatchedBeforeTouch {
            phases.removeValue(forKey: modifier)
            var effects: [ModifierEffect] = []
            if modifier.firesSoloTapOnSecondTap(for: os), let key = modifier.logicalKey(for: os) {
                effects.append(.soloTap(key))
            }
            effects.append(.phaseChanged(modifier, .off, reason: .tapped))
            return effects
        }

        if phase(for: modifier) != .latched {
            phases[modifier] = .latched
            return [.phaseChanged(modifier, .latched, reason: .tapped)]
        }
        return []
    }

    // MARK: - Tap Lifecycle (Accessory Strip)

    public mutating func tap(_ modifier: ModifierKey) -> [ModifierEffect] {
        switch phase(for: modifier) {
        case .off:
            phases[modifier] = .latched
            return [.phaseChanged(modifier, .latched, reason: .tapped)]

        case .latched:
            if modifier.firesSoloTapOnSecondTap(for: os) {
                phases.removeValue(forKey: modifier)
                var effects: [ModifierEffect] = []
                if let key = modifier.logicalKey(for: os) {
                    effects.append(.soloTap(key))
                }
                effects.append(.phaseChanged(modifier, .off, reason: .tapped))
                return effects
            }
            return enterWireState(modifier, target: .locked, reason: .locked)

        case .holding, .locked:
            activeTouches.removeValue(forKey: modifier)
            return exitWireState(modifier, reason: .unlocked)
        }
    }

    // MARK: - Consumption & Promotion

    public mutating func otherKeyPressed() -> ModifierConsumption {
        var effects = promotePendingTouchesToHold()

        let fnPhase = phase(for: .fn)
        let usedFn = fnPhase.isActive
        if fnPhase == .latched {
            phases.removeValue(forKey: .fn)
            effects.append(.phaseChanged(.fn, .off, reason: .consumed))
        }

        let latchedResult = consumeLatchedModifiers(in: Set(ModifierKey.allCases))
        effects += latchedResult.effects
        return ModifierConsumption(effects: effects, latchedKeys: latchedResult.keys, usedFn: usedFn)
    }

    public mutating func pointerAction() -> [ModifierEffect] {
        promotePendingTouchesToHold()
    }

    public mutating func consumeLatched(
        _ subset: Set<ModifierKey> = Set(ModifierKey.allCases)
    ) -> ModifierConsumption {
        let usedFn = subset.contains(.fn) && isActive(.fn)
        var effects: [ModifierEffect] = []
        if subset.contains(.fn), phase(for: .fn) == .latched {
            phases.removeValue(forKey: .fn)
            effects.append(.phaseChanged(.fn, .off, reason: .consumed))
        }
        let latchedResult = consumeLatchedModifiers(in: subset)
        effects += latchedResult.effects
        return ModifierConsumption(effects: effects, latchedKeys: latchedResult.keys, usedFn: usedFn)
    }

    public mutating func releaseAll() -> [ModifierEffect] {
        var effects: [ModifierEffect] = []
        for modifier in ModifierKey.allCases where wireHeld.contains(modifier) {
            if let key = modifier.logicalKey(for: os) {
                effects.append(.key(key, down: false))
            }
        }
        for modifier in ModifierKey.allCases where phase(for: modifier) != .off {
            effects.append(.phaseChanged(modifier, .off, reason: .reset))
        }
        wireHeld.removeAll()
        activeTouches.removeAll()
        phases.removeAll()
        return effects
    }

    public mutating func setOS(_ nextOS: RemoteKeyboardOS) -> [ModifierEffect] {
        guard os != nextOS else { return [] }
        let effects = releaseAll()
        os = nextOS
        return effects
    }

    // MARK: - Private Helpers

    private mutating func promotePendingTouchesToHold() -> [ModifierEffect] {
        var effects: [ModifierEffect] = []
        for modifier in ModifierKey.allCases {
            guard var touch = activeTouches[modifier],
                  !touch.promotedToHold,
                  !touch.promotedToLock,
                  !touch.wasLockedBeforeTouch else { continue }
            touch.promotedToHold = true
            activeTouches[modifier] = touch
            effects += enterWireState(modifier, target: .holding, reason: .promotedToHold)
        }
        return effects
    }

    private mutating func consumeLatchedModifiers(
        in subset: Set<ModifierKey>
    ) -> (effects: [ModifierEffect], keys: [LogicalKey]) {
        var effects: [ModifierEffect] = []
        var keys: [LogicalKey] = []
        for modifier in ModifierKey.allCases where modifier != .fn && subset.contains(modifier) {
            guard phase(for: modifier) == .latched else { continue }
            phases.removeValue(forKey: modifier)
            effects.append(.phaseChanged(modifier, .off, reason: .consumed))
            if !wireHeld.contains(modifier), let key = modifier.logicalKey(for: os) {
                keys.append(key)
            }
        }
        return (effects, keys)
    }

    private mutating func enterWireState(
        _ modifier: ModifierKey,
        target: ModifierPhase,
        reason: ModifierTransitionReason
    ) -> [ModifierEffect] {
        phases[modifier] = target
        var effects: [ModifierEffect] = []
        if let key = modifier.logicalKey(for: os), !wireHeld.contains(modifier) {
            wireHeld.insert(modifier)
            effects.append(.key(key, down: true))
        }
        effects.append(.phaseChanged(modifier, target, reason: reason))
        return effects
    }

    private mutating func exitWireState(
        _ modifier: ModifierKey,
        reason: ModifierTransitionReason
    ) -> [ModifierEffect] {
        phases.removeValue(forKey: modifier)
        var effects: [ModifierEffect] = []
        if wireHeld.remove(modifier) != nil, let key = modifier.logicalKey(for: os) {
            effects.append(.key(key, down: false))
        }
        effects.append(.phaseChanged(modifier, .off, reason: reason))
        return effects
    }
}
