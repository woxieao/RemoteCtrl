import CoreGraphics
import Foundation

/// Single-source-of-truth Desired-vs-Actual reconciler for remote desktop resolution.
/// Regardless of what triggers a layout change (device rotation, fold/unfold, inner/outer display switch,
/// docking/collapsing the input deck, or DISP channel readiness), every event only updates objective state
/// (`viewportSize`, `actualServerSize`, `isDispReady`) and calls `reconcile()`.
/// Eliminates all event-ordering races and dropped early resizes.
@MainActor
public final class DisplayViewportReconciler {
    public struct TargetResolution: Equatable, Sendable {
        public let width: UInt32
        public let height: UInt32
        public let scaleFactor: UInt32
    }

    public var onDispatchResize: (@MainActor (TargetResolution) -> Void)?

    private var viewportSize: CGSize = .zero
    private var displayScale: CGFloat = 2.0
    private var actualServerSize: CGSize = .zero
    private var lockedScaleFactor: UInt32?

    private var isConnected: Bool = false
    private var supportsDynamicResize: Bool = false
    private var isDispReady: Bool = false

    private var lastDispatchedAt: ContinuousClock.Instant?
    private var lastDispatchedTarget: TargetResolution?
    private var retryCountForCurrentTarget: Int = 0
    private var reconcileTask: Task<Void, Never>?

    private let settleDebounceMs: Int = 340
    private let minDispatchIntervalMs: Int = 650

    public init() {}

    // MARK: - Objective State Updates

    public func updateViewport(size: CGSize, displayScale: CGFloat) {
        guard size.width > 40, size.height > 40 else { return }
        let changed = abs(size.width - viewportSize.width) > 3
            || abs(size.height - viewportSize.height) > 3
            || abs(max(displayScale, 1.0) - self.displayScale) > 0.05
        viewportSize = size
        self.displayScale = max(displayScale, 1.0)
        if changed {
            retryCountForCurrentTarget = 0
            reconcile(immediate: false)
        }
    }

    public func initialConnectionTarget(fallbackWidth: UInt32, fallbackHeight: UInt32) -> TargetResolution {
        guard viewportSize.width > 40, viewportSize.height > 40 else {
            let safeW = UInt32(max(640, min(3840, (Int(fallbackWidth) / 4) * 4)))
            let safeH = UInt32(max(480, min(2400, (Int(fallbackHeight) / 4) * 4)))
            return TargetResolution(width: safeW, height: safeH, scaleFactor: lockedScaleFactor ?? 150)
        }
        return computeDesiredResolution(for: viewportSize, displayScale: displayScale)
    }

    public func markConnected(actualWidth: Int, actualHeight: Int, supportsDynamicResize: Bool) {
        self.isConnected = true
        self.supportsDynamicResize = supportsDynamicResize
        self.actualServerSize = CGSize(width: CGFloat(actualWidth), height: CGFloat(actualHeight))
        self.retryCountForCurrentTarget = 0
        reconcile(immediate: false)
    }

    public func markDynamicDisplayReady() {
        guard !isDispReady else { return }
        isDispReady = true
        retryCountForCurrentTarget = 0
        reconcile(immediate: true)
    }

    public func updateActualServerSize(width: Int, height: Int) {
        let next = CGSize(width: CGFloat(width), height: CGFloat(height))
        guard abs(next.width - actualServerSize.width) > 1 || abs(next.height - actualServerSize.height) > 1 else {
            return
        }
        actualServerSize = next
        if isConvergedWithDesired() {
            reconcileTask?.cancel()
            reconcileTask = nil
            retryCountForCurrentTarget = 0
        }
    }

    public func markDisconnected() {
        reconcileTask?.cancel()
        reconcileTask = nil
        isConnected = false
        isDispReady = false
        lastDispatchedTarget = nil
        retryCountForCurrentTarget = 0
    }

    // MARK: - Pure Desired Resolution Calculation (4px Aligned + Locked DPI + Min Short Edge)

    public func computeDesiredResolution(for viewport: CGSize, displayScale: CGFloat) -> TargetResolution {
        let scale: UInt32
        if let locked = lockedScaleFactor {
            scale = locked
        } else {
            // Lock DPI once per session: 150% on iPhone / Duo, 125% on full-size iPads
            let initial: UInt32 = min(viewport.width, viewport.height) < 760 ? 150 : 125
            lockedScaleFactor = initial
            scale = initial
        }

        let effScale = min(displayScale, 2.0)
        var rawW = viewport.width * effScale
        var rawH = viewport.height * effScale

        // Guarantee Windows-accepted minimum logical short edge (>= 600 logical px, e.g. 900 physical px at 150% DPI)
        // so ultra-wide landscape splits scale proportionally instead of being rejected by Windows DISP.
        let minShortEdge = CGFloat(scale) / 100.0 * 600.0
        let currentShort = min(rawW, rawH)
        if currentShort < minShortEdge, currentShort > 0 {
            let boost = minShortEdge / currentShort
            rawW *= boost
            rawH *= boost
        }

        let maxLongEdge: CGFloat = 3072
        let minLongEdge: CGFloat = 1280
        let longEdge = max(rawW, rawH)
        if longEdge > maxLongEdge {
            let factor = maxLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        } else if longEdge < minLongEdge {
            let factor = minLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        }

        // Align to 4-pixel boundaries for crisp AVC444 / H.264 chroma stride alignment
        let w = UInt32(max(640, min(3840, (Int(rawW.rounded()) / 4) * 4)))
        let h = UInt32(max(480, min(2400, (Int(rawH.rounded()) / 4) * 4)))
        return TargetResolution(width: w, height: h, scaleFactor: scale)
    }

    // MARK: - Idempotent Convergence Loop

    private func isConvergedWithDesired() -> Bool {
        guard viewportSize.width > 40, viewportSize.height > 40 else { return true }
        let desired = computeDesiredResolution(for: viewportSize, displayScale: displayScale)
        return abs(actualServerSize.width - CGFloat(desired.width)) <= 8
            && abs(actualServerSize.height - CGFloat(desired.height)) <= 8
    }

    private func reconcile(immediate: Bool) {
        reconcileTask?.cancel()
        reconcileTask = nil

        guard isConnected, supportsDynamicResize, isDispReady else { return }
        guard viewportSize.width > 40, viewportSize.height > 40 else { return }
        guard !isConvergedWithDesired() else { return }

        let delayMs = immediate ? 60 : settleDebounceMs
        reconcileTask = Task { @MainActor [weak self] in
            if delayMs > 0 {
                try? await Task.sleep(for: .milliseconds(delayMs))
            }
            guard !Task.isCancelled, let self, self.isConnected, self.isDispReady else { return }

            if let prev = self.lastDispatchedAt {
                let elapsed = prev.duration(to: .now)
                let minGap = Duration.milliseconds(self.minDispatchIntervalMs)
                if elapsed < minGap {
                    try? await Task.sleep(for: minGap - elapsed)
                    guard !Task.isCancelled, self.isConnected, self.isDispReady else { return }
                }
            }

            guard self.viewportSize.width > 40, self.viewportSize.height > 40 else { return }
            let desired = self.computeDesiredResolution(for: self.viewportSize, displayScale: self.displayScale)
            let alreadyMatched = abs(self.actualServerSize.width - CGFloat(desired.width)) <= 8
                && abs(self.actualServerSize.height - CGFloat(desired.height)) <= 8
            guard !alreadyMatched else { return }

            if self.lastDispatchedTarget == desired && self.retryCountForCurrentTarget >= 2 {
                return
            }
            if self.lastDispatchedTarget == desired {
                self.retryCountForCurrentTarget += 1
            } else {
                self.lastDispatchedTarget = desired
                self.retryCountForCurrentTarget = 1
            }

            self.lastDispatchedAt = .now
            DiagnosticLog.shared.log(
                .info,
                category: "Display",
                "收敛自适应分辨率: 实际 \(Int(self.actualServerSize.width))x\(Int(self.actualServerSize.height)) -> 目标 \(desired.width)x\(desired.height) @\(desired.scaleFactor)%"
            )
            self.onDispatchResize?(desired)

            // Safety verification: if server ignores or coalesces a DISP PDU, allow one follow-up check after 1.8s
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled, self.isConnected, self.isDispReady else { return }
            if !self.isConvergedWithDesired() && self.retryCountForCurrentTarget < 2 {
                self.reconcile(immediate: true)
            }
        }
    }
}
