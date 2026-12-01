import Testing
@testable import DecktopCore

@Suite("TrackpadGestureMachine")
struct TrackpadGestureMachineTests {
    @Test("Single-finger tap in locked trackpad mode emits left click")
    func singleFingerTapLeftClick() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        let began = machine.began([TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now)], now: clock.now)
        #expect(began.isEmpty)

        clock.advance(by: 0.08)
        let ended = machine.ended([TouchSample(id: 1, x: 101, y: 100, timestamp: clock.now)], now: clock.now, cancelled: false)
        #expect(ended == [.tapButton(.left)])
    }

    @Test("Tap followed by immediate press-and-slide enters tap-hold drag")
    func doubleTapAndHoldDrag() {
        let clock = ManualClock(now: 1.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        // First tap
        _ = machine.began([TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now)], now: clock.now)
        clock.advance(by: 0.06)
        _ = machine.ended([TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now)], now: clock.now, cancelled: false)

        // Second touch within 280ms and 32pt, then slide >= 5pt
        clock.advance(by: 0.12)
        _ = machine.began([TouchSample(id: 2, x: 104, y: 102, timestamp: clock.now)], now: clock.now)
        clock.advance(by: 0.04)
        let moved = machine.moved([TouchSample(id: 2, x: 112, y: 102, timestamp: clock.now)], now: clock.now)
        #expect(moved.first == .beginTapHoldDrag)
        #expect(moved.count == 2)

        clock.advance(by: 0.20)
        let ended = machine.ended([TouchSample(id: 2, x: 140, y: 110, timestamp: clock.now)], now: clock.now, cancelled: false)
        #expect(ended == [.endTapHoldDrag])
    }

    @Test("Two-finger tap emits right click and three-finger tap emits middle click")
    func multiFingerTaps() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 80, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 140, y: 100, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.09)
        let rightTap = machine.ended([
            TouchSample(id: 1, x: 80, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 140, y: 100, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(rightTap == [.tapButton(.right)])

        clock.advance(by: 0.50)
        _ = machine.began([
            TouchSample(id: 3, x: 60, y: 100, timestamp: clock.now),
            TouchSample(id: 4, x: 110, y: 100, timestamp: clock.now),
            TouchSample(id: 5, x: 160, y: 100, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.10)
        let middleTap = machine.ended([
            TouchSample(id: 3, x: 60, y: 100, timestamp: clock.now),
            TouchSample(id: 4, x: 110, y: 100, timestamp: clock.now),
            TouchSample(id: 5, x: 160, y: 100, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(middleTap == [.tapButton(.middle)])
    }

    @Test("Holding single finger still for 360ms emits right click")
    func longPress360msRightClick() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([TouchSample(id: 1, x: 120, y: 120, timestamp: clock.now)], now: clock.now)
        #expect(machine.needsPeriodicTick)

        clock.advance(by: 0.35)
        let early = machine.tick(now: clock.now)
        #expect(early.isEmpty)

        clock.advance(by: 0.01)
        let fired = machine.tick(now: clock.now)
        #expect(fired == [.tapButton(.right)])

        // Lifting afterwards does not emit a second click
        clock.advance(by: 0.10)
        let lift = machine.ended([TouchSample(id: 1, x: 120, y: 120, timestamp: clock.now)], now: clock.now, cancelled: false)
        #expect(lift.isEmpty)
    }

    @Test("Co-directional two-finger drag enters scroll mode and emits scroll deltas")
    func twoFingerScroll() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 100, timestamp: clock.now)
        ], now: clock.now)

        clock.advance(by: 0.03)
        let engage = machine.moved([
            TouchSample(id: 1, x: 100, y: 120, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 120, timestamp: clock.now)
        ], now: clock.now)
        #expect(engage == [.resetScroll])
        #expect(machine.haloStyle == .scroll)

        clock.advance(by: 0.02)
        let delta = machine.moved([
            TouchSample(id: 1, x: 100, y: 135, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 135, timestamp: clock.now)
        ], now: clock.now)
        #expect(delta == [.scroll(dx: 0, dy: 15)])
    }

    @Test("Opposing two-finger pinch locks into zoom and never flips back to scroll mid-gesture")
    func opposingPinchLocksIntoZoom() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 200, y: 100, timestamp: clock.now)
        ], now: clock.now)

        clock.advance(by: 0.03)
        let pinch = machine.moved([
            TouchSample(id: 1, x: 80, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 220, y: 100, timestamp: clock.now)
        ], now: clock.now)
        #expect(pinch == [.zoomStarted])
        #expect(machine.haloStyle == .pinchZoom)

        // Co-directional movement while still holding stays in zoom/pan, never emits .scroll
        clock.advance(by: 0.03)
        let panWhileZooming = machine.moved([
            TouchSample(id: 1, x: 80, y: 130, timestamp: clock.now),
            TouchSample(id: 2, x: 220, y: 130, timestamp: clock.now)
        ], now: clock.now)
        #expect(panWhileZooming == [.zoomViewport(scaleMultiplier: 1.0, panDX: 0, panDY: 30)])

        let end = machine.ended([
            TouchSample(id: 1, x: 80, y: 130, timestamp: clock.now),
            TouchSample(id: 2, x: 220, y: 130, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(end == [.snapViewportOverview])
    }

    @Test("Three-finger horizontal swipe opens switcher and steps every 54pt")
    func threeFingerWindowSwitchStepsEvery54pt() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 140, y: 100, timestamp: clock.now),
            TouchSample(id: 3, x: 180, y: 100, timestamp: clock.now)
        ], now: clock.now)

        clock.advance(by: 0.04)
        let begin = machine.moved([
            TouchSample(id: 1, x: 140, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 180, y: 100, timestamp: clock.now),
            TouchSample(id: 3, x: 220, y: 100, timestamp: clock.now)
        ], now: clock.now)
        #expect(begin == [.performShortcut(.windowSwitchBegin(forward: true), haptic: .modeSwitch)])

        // Move centroid +110pt -> two 54pt steps
        clock.advance(by: 0.04)
        let steps = machine.moved([
            TouchSample(id: 1, x: 250, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 290, y: 100, timestamp: clock.now),
            TouchSample(id: 3, x: 330, y: 100, timestamp: clock.now)
        ], now: clock.now)
        #expect(steps == [
            .performShortcut(.windowSwitchStep(forward: true), haptic: .step),
            .performShortcut(.windowSwitchStep(forward: true), haptic: .step)
        ])

        let release = machine.ended([
            TouchSample(id: 1, x: 250, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 290, y: 100, timestamp: clock.now),
            TouchSample(id: 3, x: 330, y: 100, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(release == [.performShortcut(.windowSwitchEnd, haptic: .none)])
    }

    @Test("Third finger arriving within 180ms of scroll start upgrades to three-finger gesture")
    func thirdFingerWithin180msUpgradesFromScroll() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 200, timestamp: clock.now),
            TouchSample(id: 2, x: 150, y: 200, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.03)
        _ = machine.moved([
            TouchSample(id: 1, x: 100, y: 185, timestamp: clock.now),
            TouchSample(id: 2, x: 150, y: 185, timestamp: clock.now)
        ], now: clock.now)
        #expect(machine.haloStyle == .scroll)

        // Third finger arrives 100ms after scroll started (< 180ms)
        clock.advance(by: 0.10)
        let upgrade = machine.began([
            TouchSample(id: 3, x: 200, y: 185, timestamp: clock.now)
        ], now: clock.now)
        #expect(upgrade == [.resetScroll])
        #expect(machine.haloStyle == .threeFinger)

        clock.advance(by: 0.04)
        let swipeUp = machine.moved([
            TouchSample(id: 1, x: 100, y: 140, timestamp: clock.now),
            TouchSample(id: 2, x: 150, y: 140, timestamp: clock.now),
            TouchSample(id: 3, x: 200, y: 140, timestamp: clock.now)
        ], now: clock.now)
        #expect(swipeUp == [.performShortcut(.taskView, haptic: .modeSwitch)])
    }

    @Test("Keyboard mode 14pt glide cancels pending key without keyDown and morphs to trackpad")
    func keyboardQuickGlideCancelsKeyAndMovesCursor() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: false)

        let down = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now, keyID: "char-f", isKeyRepeatable: true)
        ], now: clock.now)
        #expect(down == [.setKeyVisualPressed(keyID: "char-f", pressed: true)])

        clock.advance(by: 0.03)
        let glide = machine.moved([
            TouchSample(id: 1, x: 116, y: 100, timestamp: clock.now)
        ], now: clock.now)
        #expect(glide == [
            .setKeyVisualPressed(keyID: "char-f", pressed: false),
            .setSurfaceMode(.trackpad, animated: true, haptic: true),
            .beginPan
        ])

        clock.advance(by: 0.02)
        let move = machine.moved([
            TouchSample(id: 1, x: 126, y: 100, timestamp: clock.now)
        ], now: clock.now)
        #expect(move.count == 1)

        clock.advance(by: 0.05)
        let lift = machine.ended([
            TouchSample(id: 1, x: 126, y: 100, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(lift == [
            .endPan,
            .setSurfaceMode(.keyboard, animated: true, haptic: false)
        ])
    }

    @Test("Two-thumb touches spaced over 160ms apart commit immediately as typing")
    func twoThumbRolloverCommitsToTyping() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: false)

        _ = machine.began([
            TouchSample(id: 1, x: 80, y: 100, timestamp: clock.now, keyID: "char-f", isKeyRepeatable: true)
        ], now: clock.now)

        clock.advance(by: 0.20)
        let second = machine.began([
            TouchSample(id: 2, x: 220, y: 100, timestamp: clock.now, keyID: "char-j", isKeyRepeatable: true)
        ], now: clock.now)
        #expect(second == [
            .setKeyVisualPressed(keyID: "char-j", pressed: true),
            .setKeyVisualPressed(keyID: "char-f", pressed: true),
            .keyDown(keyID: "char-f"),
            .setKeyVisualPressed(keyID: "char-j", pressed: true),
            .keyDown(keyID: "char-j")
        ])
    }

    @Test("Stationary hold commit skips double repeat delay (380ms total instead of 680ms)")
    func holdCommitEliminatesDoubleRepeatDelay() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: false)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now, keyID: "char-a", isKeyRepeatable: true)
        ], now: clock.now)

        clock.advance(by: 0.32)
        let commit = machine.tick(now: clock.now)
        #expect(commit.contains(.keyDown(keyID: "char-a")))

        clock.advance(by: 0.06)
        let rep = machine.tick(now: clock.now)
        #expect(rep == [.keyRepeat(keyID: "char-a")])
    }

    @Test("Fast edge key (Backspace/Arrow/Enter) commits at 140ms and repeats at 360ms")
    func fastEdgeKeyCommitsEarlyAndRepeatsCrisply() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: false)

        _ = machine.began([
            TouchSample(id: 1, x: 350, y: 80, timestamp: clock.now, keyID: "k-bksp", isKeyRepeatable: true, isFastEdgeKey: true)
        ], now: clock.now)

        clock.advance(by: 0.14)
        let commit = machine.tick(now: clock.now)
        #expect(commit.contains(.keyDown(keyID: "k-bksp")))

        clock.advance(by: 0.22)
        let rep = machine.tick(now: clock.now)
        #expect(rep == [.keyRepeat(keyID: "k-bksp")])
    }

    @Test("Fast two-finger scroll flick coasts with decaying inertia and stops cleanly")
    func twoFingerFlickCoastsWithMomentum() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        _ = machine.began([
            TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 100, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.02)
        _ = machine.moved([
            TouchSample(id: 1, x: 100, y: 120, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 120, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.02)
        _ = machine.moved([
            TouchSample(id: 1, x: 100, y: 160, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 160, timestamp: clock.now)
        ], now: clock.now)
        clock.advance(by: 0.01)
        let lift = machine.ended([
            TouchSample(id: 1, x: 100, y: 160, timestamp: clock.now),
            TouchSample(id: 2, x: 160, y: 160, timestamp: clock.now)
        ], now: clock.now, cancelled: false)
        #expect(!lift.contains(.resetScroll))
        #expect(machine.needsPeriodicTick)

        clock.advance(by: 0.016)
        let firstCoast = machine.tick(now: clock.now)
        let hasPositiveDy = firstCoast.contains { intent in
            if case let .scroll(_, dy) = intent { return dy > 0 }
            return false
        }
        #expect(hasPositiveDy)

        var sawReset = false
        for _ in 0..<30 {
            clock.advance(by: 0.04)
            let intents = machine.tick(now: clock.now)
            if intents.contains(.resetScroll) {
                sawReset = true
                break
            }
        }
        #expect(sawReset)
        #expect(!machine.needsPeriodicTick)
    }

    @Test("Inertial scroll brakes instantly on modifier press or new finger touch")
    func scrollMomentumBrakesOnModifierOrTouch() {
        let clock = ManualClock(now: 0.0)
        var machine = TrackpadGestureMachine(enableTrackpadMorph: true, isTrackpadLocked: true)

        func triggerFlick() {
            _ = machine.began([
                TouchSample(id: 1, x: 100, y: 100, timestamp: clock.now),
                TouchSample(id: 2, x: 160, y: 100, timestamp: clock.now)
            ], now: clock.now)
            clock.advance(by: 0.02)
            _ = machine.moved([
                TouchSample(id: 1, x: 100, y: 120, timestamp: clock.now),
                TouchSample(id: 2, x: 160, y: 120, timestamp: clock.now)
            ], now: clock.now)
            clock.advance(by: 0.02)
            _ = machine.moved([
                TouchSample(id: 1, x: 100, y: 160, timestamp: clock.now),
                TouchSample(id: 2, x: 160, y: 160, timestamp: clock.now)
            ], now: clock.now)
            clock.advance(by: 0.01)
            _ = machine.ended([
                TouchSample(id: 1, x: 100, y: 160, timestamp: clock.now),
                TouchSample(id: 2, x: 160, y: 160, timestamp: clock.now)
            ], now: clock.now, cancelled: false)
        }

        triggerFlick()
        #expect(machine.needsPeriodicTick)
        let brakeMod = machine.cancelScrollMomentum()
        #expect(brakeMod == [.resetScroll])
        #expect(!machine.needsPeriodicTick)

        clock.advance(by: 0.2)
        triggerFlick()
        #expect(machine.needsPeriodicTick)
        clock.advance(by: 0.01)
        let brakeTouch = machine.began([TouchSample(id: 9, x: 120, y: 120, timestamp: clock.now)], now: clock.now)
        #expect(brakeTouch == [.resetScroll])
    }
}
