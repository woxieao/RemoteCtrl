import Foundation

public struct ReconcilePollResult: Hashable, Sendable {
    public let dispatch: TargetResolution?
    public let nextDelay: TimeInterval?

    public init(dispatch: TargetResolution?, nextDelay: TimeInterval?) {
        self.dispatch = dispatch
        self.nextDelay = nextDelay
    }
}

/// Pure Desired-vs-Actual resolution convergence scheduler backed by `InteractionTuning.Reconcile`.
public struct ReconcileScheduler: Sendable {
    private var viewportWidth: Double = 0
    private var viewportHeight: Double = 0
    private var displayScale: Double = 2.0
    private var actualWidth: Int = 0
    private var actualHeight: Int = 0
    public private(set) var lockedScaleFactor: UInt32?

    public private(set) var isConnected: Bool = false
    public private(set) var supportsDynamicResize: Bool = false
    public private(set) var isDispReady: Bool = false

    private var lastDispatchedAt: TimeInterval?
    private var lastDispatchedTarget: TargetResolution?
    private var retryCountForCurrentTarget: Int = 0
    private var pendingDueTime: TimeInterval?

    public init() {}

    public mutating func initialConnectionTarget(fallbackWidth: UInt32, fallbackHeight: UInt32) -> TargetResolution {
        let minDim = InteractionTuning.Reconcile.minViewportDimension
        guard viewportWidth > minDim, viewportHeight > minDim else {
            return ResolutionPolicy.fallbackTarget(
                width: fallbackWidth,
                height: fallbackHeight,
                scaleFactor: lockedScaleFactor ?? 150
            )
        }
        return computeDesired()
    }

    public mutating func updateViewport(
        width: Double,
        height: Double,
        displayScale: Double,
        now: TimeInterval
    ) -> TimeInterval? {
        let minDim = InteractionTuning.Reconcile.minViewportDimension
        guard width > minDim, height > minDim else { return pendingRemainingDelay(now: now) }
        let normalizedScale = max(displayScale, 1.0)
        let sizeDelta = InteractionTuning.Reconcile.viewportChangeDelta
        let changed = abs(width - viewportWidth) > sizeDelta
            || abs(height - viewportHeight) > sizeDelta
            || abs(normalizedScale - self.displayScale) > InteractionTuning.Reconcile.scaleChangeDelta
        viewportWidth = width
        viewportHeight = height
        self.displayScale = normalizedScale
        if changed {
            retryCountForCurrentTarget = 0
            return scheduleIfNeeded(now: now, debounce: InteractionTuning.Reconcile.settleDebounceSec)
        }
        return pendingRemainingDelay(now: now)
    }

    public mutating func markConnected(
        actualWidth: Int,
        actualHeight: Int,
        supportsDynamicResize: Bool,
        now: TimeInterval
    ) -> TimeInterval? {
        self.isConnected = true
        self.supportsDynamicResize = supportsDynamicResize
        self.actualWidth = actualWidth
        self.actualHeight = actualHeight
        self.retryCountForCurrentTarget = 0
        return scheduleIfNeeded(now: now, debounce: InteractionTuning.Reconcile.settleDebounceSec)
    }

    public mutating func markDynamicDisplayReady(now: TimeInterval) -> TimeInterval? {
        guard !isDispReady else { return pendingRemainingDelay(now: now) }
        isDispReady = true
        retryCountForCurrentTarget = 0
        return scheduleIfNeeded(now: now, debounce: InteractionTuning.Reconcile.immediateDebounceSec)
    }

    public mutating func updateActualServerSize(width: Int, height: Int, now: TimeInterval) -> TimeInterval? {
        guard abs(width - actualWidth) > 1 || abs(height - actualHeight) > 1 else {
            return pendingRemainingDelay(now: now)
        }
        actualWidth = width
        actualHeight = height
        let minDim = InteractionTuning.Reconcile.minViewportDimension
        if viewportWidth > minDim, viewportHeight > minDim {
            let desired = computeDesired()
            if ResolutionPolicy.isConverged(actualWidth: actualWidth, actualHeight: actualHeight, desired: desired) {
                pendingDueTime = nil
                retryCountForCurrentTarget = 0
                return nil
            }
        }
        return pendingRemainingDelay(now: now)
    }

    public mutating func markDisconnected() {
        isConnected = false
        isDispReady = false
        lastDispatchedTarget = nil
        retryCountForCurrentTarget = 0
        pendingDueTime = nil
    }

    public var actualServerSize: (width: Int, height: Int) {
        (actualWidth, actualHeight)
    }

    public mutating func poll(now: TimeInterval) -> ReconcilePollResult {
        let minDim = InteractionTuning.Reconcile.minViewportDimension
        let maxRetries = InteractionTuning.Reconcile.maxRetriesPerTarget
        let minInterval = InteractionTuning.Reconcile.minDispatchIntervalSec
        let followUp = InteractionTuning.Reconcile.verificationFollowUpSec

        guard isConnected, supportsDynamicResize, isDispReady,
              viewportWidth > minDim, viewportHeight > minDim else {
            pendingDueTime = nil
            return ReconcilePollResult(dispatch: nil, nextDelay: nil)
        }

        let desired = computeDesired()
        if ResolutionPolicy.isConverged(actualWidth: actualWidth, actualHeight: actualHeight, desired: desired) {
            pendingDueTime = nil
            retryCountForCurrentTarget = 0
            return ReconcilePollResult(dispatch: nil, nextDelay: nil)
        }

        if lastDispatchedTarget == desired && retryCountForCurrentTarget >= maxRetries {
            pendingDueTime = nil
            return ReconcilePollResult(dispatch: nil, nextDelay: nil)
        }

        guard let due = pendingDueTime else {
            return ReconcilePollResult(dispatch: nil, nextDelay: nil)
        }

        if now < due - 1e-6 {
            return ReconcilePollResult(dispatch: nil, nextDelay: due - now)
        }

        if let prev = lastDispatchedAt, now < prev + minInterval - 1e-6 {
            let throttledDue = prev + minInterval
            pendingDueTime = throttledDue
            return ReconcilePollResult(dispatch: nil, nextDelay: throttledDue - now)
        }

        if lastDispatchedTarget == desired {
            retryCountForCurrentTarget += 1
        } else {
            lastDispatchedTarget = desired
            retryCountForCurrentTarget = 1
        }
        lastDispatchedAt = now

        if retryCountForCurrentTarget < maxRetries {
            pendingDueTime = now + followUp
            return ReconcilePollResult(dispatch: desired, nextDelay: followUp)
        } else {
            pendingDueTime = nil
            return ReconcilePollResult(dispatch: desired, nextDelay: nil)
        }
    }

    // MARK: - Private Helpers

    private mutating func computeDesired() -> TargetResolution {
        let target = ResolutionPolicy.desiredResolution(
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight,
            displayScale: displayScale,
            lockedScaleFactor: lockedScaleFactor
        )
        if lockedScaleFactor == nil {
            lockedScaleFactor = target.scaleFactor
        }
        return target
    }

    private mutating func scheduleIfNeeded(now: TimeInterval, debounce: TimeInterval) -> TimeInterval? {
        let minDim = InteractionTuning.Reconcile.minViewportDimension
        guard isConnected, supportsDynamicResize, isDispReady,
              viewportWidth > minDim, viewportHeight > minDim else {
            pendingDueTime = nil
            return nil
        }

        let desired = computeDesired()
        if ResolutionPolicy.isConverged(actualWidth: actualWidth, actualHeight: actualHeight, desired: desired) {
            pendingDueTime = nil
            return nil
        }
        if lastDispatchedTarget == desired && retryCountForCurrentTarget >= InteractionTuning.Reconcile.maxRetriesPerTarget {
            pendingDueTime = nil
            return nil
        }

        var due = now + debounce
        if let prev = lastDispatchedAt {
            due = max(due, prev + InteractionTuning.Reconcile.minDispatchIntervalSec)
        }
        pendingDueTime = due
        return max(0, due - now)
    }

    private func pendingRemainingDelay(now: TimeInterval) -> TimeInterval? {
        guard let due = pendingDueTime else { return nil }
        return max(0, due - now)
    }
}
