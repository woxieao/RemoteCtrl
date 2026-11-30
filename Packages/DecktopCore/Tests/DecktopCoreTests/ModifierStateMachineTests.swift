import Testing
@testable import DecktopCore

@Suite("ModifierStateMachine")
struct ModifierStateMachineTests {
    @Test("Quick tap latches modifier and next key consumes it")
    func quickTapLatchesAndConsumes() {
        let clock = ManualClock(now: 10.0)
        var machine = ModifierStateMachine(os: .windows)

        let downEffects = machine.touchDown(.ctrl, now: clock.now)
        #expect(downEffects == [.phaseChanged(.ctrl, .latched, reason: .tapped)])
        #expect(machine.phase(for: .ctrl) == .latched)

        clock.advance(by: 0.08)
        let upEffects = machine.touchUp(.ctrl)
        #expect(upEffects.isEmpty)
        #expect(machine.phase(for: .ctrl) == .latched)

        let consumed = machine.otherKeyPressed()
        #expect(consumed.latchedKeys == [.leftControl])
        #expect(consumed.effects == [.phaseChanged(.ctrl, .off, reason: .consumed)])
        #expect(machine.phase(for: .ctrl) == .off)
    }

    @Test("Second tap on latched Shift or Windows Super emits solo tap")
    func secondTapOnShiftAndSuperEmitsSoloTap() {
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.shift, now: 0.0)
        _ = machine.touchUp(.shift)
        _ = machine.touchDown(.shift, now: 0.12)
        let shiftEffects = machine.touchUp(.shift)
        #expect(shiftEffects == [
            .soloTap(.leftShift),
            .phaseChanged(.shift, .off, reason: .tapped)
        ])

        _ = machine.touchDown(.meta, now: 1.0)
        _ = machine.touchUp(.meta)
        _ = machine.touchDown(.meta, now: 1.15)
        let superEffects = machine.touchUp(.meta)
        #expect(superEffects == [
            .soloTap(.leftSuper),
            .phaseChanged(.meta, .off, reason: .tapped)
        ])
    }

    @Test("Second tap on latched Ctrl on deck cancels latch without wire output")
    func secondTapOnCtrlCancelsLatch() {
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.ctrl, now: 0.0)
        _ = machine.touchUp(.ctrl)
        _ = machine.touchDown(.ctrl, now: 0.10)
        let effects = machine.touchUp(.ctrl)

        #expect(effects == [.phaseChanged(.ctrl, .off, reason: .tapped)])
        #expect(machine.phase(for: .ctrl) == .off)
    }

    @Test("Pressing another key while holding modifier promotes to continuous hold and releases on lift")
    func simultaneousHoldAndRelease() {
        let clock = ManualClock(now: 0.0)
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.ctrl, now: clock.now)
        clock.advance(by: 0.06)

        let firstKey = machine.otherKeyPressed()
        #expect(firstKey.latchedKeys.isEmpty)
        #expect(firstKey.effects == [
            .key(.leftControl, down: true),
            .phaseChanged(.ctrl, .holding, reason: .promotedToHold)
        ])
        #expect(machine.phase(for: .ctrl) == .holding)
        #expect(machine.isWireHeld(.leftControl))

        // Holding past 360ms after already promoting to hold does not lock it
        clock.advance(by: 0.40)
        let tickEffects = machine.tick(now: clock.now)
        #expect(tickEffects.isEmpty)
        #expect(machine.phase(for: .ctrl) == .holding)

        let liftEffects = machine.touchUp(.ctrl)
        #expect(liftEffects == [
            .key(.leftControl, down: false),
            .phaseChanged(.ctrl, .off, reason: .holdReleased)
        ])
        #expect(!machine.isWireHeld(.leftControl))
    }

    @Test("Holding modifier for 360ms locks it and next tap unlocks")
    func longPressLocksAndTapUnlocks() {
        let clock = ManualClock(now: 5.0)
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.alt, now: clock.now)
        #expect(machine.hasPendingLockTimer)

        clock.advance(by: 0.35)
        let earlyTick = machine.tick(now: clock.now)
        #expect(earlyTick.isEmpty)

        clock.advance(by: 0.01)
        let lockEffects = machine.tick(now: clock.now)
        #expect(lockEffects == [
            .key(.leftAlt, down: true),
            .phaseChanged(.alt, .locked, reason: .locked)
        ])
        #expect(!machine.hasPendingLockTimer)

        let liftAfterLock = machine.touchUp(.alt)
        #expect(liftAfterLock.isEmpty)
        #expect(machine.phase(for: .alt) == .locked)

        // Subsequent tap unlocks cleanly
        clock.advance(by: 0.50)
        let unlockDown = machine.touchDown(.alt, now: clock.now)
        #expect(unlockDown.isEmpty)
        let unlockUp = machine.touchUp(.alt)
        #expect(unlockUp == [
            .key(.leftAlt, down: false),
            .phaseChanged(.alt, .off, reason: .unlocked)
        ])
        #expect(machine.phase(for: .alt) == .off)
    }

    @Test("Pointer action promotes pending modifier to hold")
    func pointerActionPromotesPendingModifier() {
        var machine = ModifierStateMachine(os: .macOS)
        _ = machine.touchDown(.meta, now: 1.0)

        let effects = machine.pointerAction()
        #expect(effects == [
            .key(.leftCommand, down: true),
            .phaseChanged(.meta, .holding, reason: .promotedToHold)
        ])

        let upEffects = machine.touchUp(.meta)
        #expect(upEffects == [
            .key(.leftCommand, down: false),
            .phaseChanged(.meta, .off, reason: .holdReleased)
        ])
    }

    @Test("Fn modifier updates layer state without emitting wire keys")
    func fnModifierProducesNoWireKeys() {
        let clock = ManualClock(now: 0.0)
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.fn, now: clock.now)
        _ = machine.touchUp(.fn)
        #expect(machine.phase(for: .fn) == .latched)

        let consumed = machine.otherKeyPressed()
        #expect(consumed.usedFn)
        #expect(consumed.latchedKeys.isEmpty)
        #expect(consumed.effects == [.phaseChanged(.fn, .off, reason: .consumed)])

        // Long-press lock on Fn emits no wire key
        _ = machine.touchDown(.fn, now: clock.now)
        clock.advance(by: 0.36)
        let lockEffects = machine.tick(now: clock.now)
        #expect(lockEffects == [.phaseChanged(.fn, .locked, reason: .locked)])
    }

    @Test("Accessory strip tap cycles off -> latched -> locked -> off for Ctrl and macOS Command")
    func accessoryTapCycle() {
        var machine = ModifierStateMachine(os: .macOS)

        let first = machine.tap(.meta)
        #expect(first == [.phaseChanged(.meta, .latched, reason: .tapped)])

        let second = machine.tap(.meta)
        #expect(second == [
            .key(.leftCommand, down: true),
            .phaseChanged(.meta, .locked, reason: .locked)
        ])

        let third = machine.tap(.meta)
        #expect(third == [
            .key(.leftCommand, down: false),
            .phaseChanged(.meta, .off, reason: .unlocked)
        ])
    }

    @Test("releaseAll and setOS emit key-up for every wire-held modifier")
    func releaseAllAndSetOSEmitWireUp() {
        let clock = ManualClock(now: 0.0)
        var machine = ModifierStateMachine(os: .windows)

        _ = machine.touchDown(.ctrl, now: clock.now)
        _ = machine.touchDown(.meta, now: clock.now)
        clock.advance(by: 0.36)
        _ = machine.tick(now: clock.now)
        _ = machine.touchUp(.ctrl)
        _ = machine.touchUp(.meta)

        let osSwitchEffects = machine.setOS(.macOS)
        #expect(osSwitchEffects == [
            .key(.leftControl, down: false),
            .key(.leftSuper, down: false),
            .phaseChanged(.ctrl, .off, reason: .reset),
            .phaseChanged(.meta, .off, reason: .reset)
        ])
        #expect(machine.os == .macOS)
        #expect(machine.phases.isEmpty)
    }
}
