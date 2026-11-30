import CoreGraphics
import Foundation

/// `@MainActor` shell around `ReconcileScheduler`: translates objective viewport/server/DISP events
/// into timed wakeups and dispatches converged resize targets on the main actor.
@MainActor
public final class DisplayViewportReconciler {
    public var onDispatchResize: (@MainActor (TargetResolution) -> Void)?

    private let clock: any DecktopClock
    private var scheduler = ReconcileScheduler()
    private var wakeupTask: Task<Void, Never>?

    public init(clock: any DecktopClock = SystemClock()) {
        self.clock = clock
    }

    public func updateViewport(size: CGSize, displayScale: CGFloat) {
        let delay = scheduler.updateViewport(
            width: Double(size.width),
            height: Double(size.height),
            displayScale: Double(displayScale),
            now: clock.now
        )
        scheduleWakeup(after: delay)
    }

    public func initialConnectionTarget(fallbackWidth: UInt32, fallbackHeight: UInt32) -> TargetResolution {
        scheduler.initialConnectionTarget(fallbackWidth: fallbackWidth, fallbackHeight: fallbackHeight)
    }

    public func markConnected(actualWidth: Int, actualHeight: Int, supportsDynamicResize: Bool) {
        let delay = scheduler.markConnected(
            actualWidth: actualWidth,
            actualHeight: actualHeight,
            supportsDynamicResize: supportsDynamicResize,
            now: clock.now
        )
        scheduleWakeup(after: delay)
    }

    public func markDynamicDisplayReady() {
        let delay = scheduler.markDynamicDisplayReady(now: clock.now)
        scheduleWakeup(after: delay)
    }

    public func updateActualServerSize(width: Int, height: Int) {
        let delay = scheduler.updateActualServerSize(width: width, height: height, now: clock.now)
        scheduleWakeup(after: delay)
    }

    public func markDisconnected() {
        wakeupTask?.cancel()
        wakeupTask = nil
        scheduler.markDisconnected()
    }

    private func scheduleWakeup(after delay: TimeInterval?) {
        wakeupTask?.cancel()
        wakeupTask = nil
        guard let delay else { return }

        let waitMs = max(1, Int((delay * 1000.0).rounded(.up)))
        wakeupTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(waitMs))
            guard !Task.isCancelled, let self else { return }
            self.pollScheduler()
        }
    }

    private func pollScheduler() {
        let actual = scheduler.actualServerSize
        let result = scheduler.poll(now: clock.now)
        if let target = result.dispatch {
            DiagnosticLog.shared.log(
                .info,
                category: "Display",
                "收敛自适应分辨率: 实际 \(actual.width)x\(actual.height) -> 目标 \(target.width)x\(target.height) @\(target.scaleFactor)%"
            )
            onDispatchResize?(target)
        }
        scheduleWakeup(after: result.nextDelay)
    }
}
