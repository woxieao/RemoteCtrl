import Testing
@testable import DecktopCore

@Suite("ReconcileScheduler")
struct ReconcileSchedulerTests {
    @Test("Does not dispatch before DISP channel is ready or when already converged")
    func gatesOnDispReadyAndConvergence() {
        let clock = ManualClock(now: 0.0)
        var scheduler = ReconcileScheduler()

        _ = scheduler.updateViewport(width: 800, height: 600, displayScale: 2.0, now: clock.now)
        let connectDelay = scheduler.markConnected(
            actualWidth: 1280,
            actualHeight: 720,
            supportsDynamicResize: true,
            now: clock.now
        )
        #expect(connectDelay == nil)

        clock.advance(by: 1.0)
        let beforeDisp = scheduler.poll(now: clock.now)
        #expect(beforeDisp.dispatch == nil)

        // When server already matches desired resolution, DISP ready produces no dispatch
        let desired = ResolutionPolicy.desiredResolution(
            viewportWidth: 800,
            viewportHeight: 600,
            displayScale: 2.0,
            lockedScaleFactor: 150
        )
        _ = scheduler.updateActualServerSize(
            width: Int(desired.width),
            height: Int(desired.height),
            now: clock.now
        )
        let readyDelay = scheduler.markDynamicDisplayReady(now: clock.now)
        #expect(readyDelay == nil)
        let convergedPoll = scheduler.poll(now: clock.now)
        #expect(convergedPoll.dispatch == nil)
    }

    @Test("Enforces 650ms minimum interval between consecutive dispatches")
    func throttlesTo650msBetweenDispatches() {
        let clock = ManualClock(now: 0.0)
        var scheduler = ReconcileScheduler()

        _ = scheduler.updateViewport(width: 800, height: 500, displayScale: 2.0, now: clock.now)
        _ = scheduler.markConnected(actualWidth: 1024, actualHeight: 768, supportsDynamicResize: true, now: clock.now)
        let initialDelay = scheduler.markDynamicDisplayReady(now: clock.now)
        #expect(initialDelay == 0.06)

        clock.advance(by: 0.06)
        let first = scheduler.poll(now: clock.now)
        #expect(first.dispatch != nil)

        // Change viewport 100ms later (t = 0.16); debounce is 340ms (t = 0.50), throttled to 0.06 + 0.65 = 0.71
        clock.advance(by: 0.10)
        let secondDelay = scheduler.updateViewport(width: 900, height: 620, displayScale: 2.0, now: clock.now)
        #expect(secondDelay != nil)

        clock.set(0.50)
        let tooSoon = scheduler.poll(now: clock.now)
        #expect(tooSoon.dispatch == nil)
        #expect(tooSoon.nextDelay != nil)

        clock.set(0.71)
        let allowed = scheduler.poll(now: clock.now)
        #expect(allowed.dispatch != nil)
    }

    @Test("Retries the same ignored target at most twice")
    func capsRetriesAtTwoForSameTarget() {
        let clock = ManualClock(now: 0.0)
        var scheduler = ReconcileScheduler()

        _ = scheduler.updateViewport(width: 820, height: 540, displayScale: 2.0, now: clock.now)
        _ = scheduler.markConnected(actualWidth: 1024, actualHeight: 768, supportsDynamicResize: true, now: clock.now)
        _ = scheduler.markDynamicDisplayReady(now: clock.now)

        clock.advance(by: 0.06)
        let attempt1 = scheduler.poll(now: clock.now)
        #expect(attempt1.dispatch != nil)
        #expect(attempt1.nextDelay == 1.80)

        // Server never resizes -> follow-up fires at +1.80s as attempt #2
        clock.advance(by: 1.80)
        let attempt2 = scheduler.poll(now: clock.now)
        #expect(attempt2.dispatch == attempt1.dispatch)
        #expect(attempt2.nextDelay == nil)

        // Attempt #3 never happens for the same target
        clock.advance(by: 5.0)
        let attempt3 = scheduler.poll(now: clock.now)
        #expect(attempt3.dispatch == nil)
        #expect(attempt3.nextDelay == nil)
    }
}
