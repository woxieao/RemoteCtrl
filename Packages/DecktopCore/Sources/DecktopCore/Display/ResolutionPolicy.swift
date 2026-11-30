import Foundation

public struct TargetResolution: Hashable, Sendable {
    public let width: UInt32
    public let height: UInt32
    public let scaleFactor: UInt32

    public init(width: UInt32, height: UInt32, scaleFactor: UInt32) {
        self.width = width
        self.height = height
        self.scaleFactor = scaleFactor
    }
}

/// Pure resolution calculation rules: 4-pixel alignment, session-locked DPI, minimum logical short edge, and long-edge clamp.
public enum ResolutionPolicy {
    public static func initialScaleFactor(viewportWidth: Double, viewportHeight: Double) -> UInt32 {
        min(viewportWidth, viewportHeight) < InteractionTuning.Reconcile.compactViewportShortEdgeThreshold ? 150 : 125
    }

    public static func fallbackTarget(
        width: UInt32,
        height: UInt32,
        scaleFactor: UInt32 = 150
    ) -> TargetResolution {
        let safeW = UInt32(max(640, min(3840, (Int(width) / 4) * 4)))
        let safeH = UInt32(max(480, min(2400, (Int(height) / 4) * 4)))
        return TargetResolution(width: safeW, height: safeH, scaleFactor: scaleFactor)
    }

    public static func desiredResolution(
        viewportWidth: Double,
        viewportHeight: Double,
        displayScale: Double,
        lockedScaleFactor: UInt32? = nil
    ) -> TargetResolution {
        let scale = lockedScaleFactor ?? initialScaleFactor(
            viewportWidth: viewportWidth,
            viewportHeight: viewportHeight
        )
        let effScale = min(max(displayScale, 1.0), 2.0)
        var rawW = viewportWidth * effScale
        var rawH = viewportHeight * effScale

        // Guarantee Windows-accepted minimum logical short edge (>= 600 logical px)
        let minShortEdge = Double(scale) / 100.0 * InteractionTuning.Reconcile.minLogicalShortEdgePx
        let currentShort = min(rawW, rawH)
        if currentShort < minShortEdge, currentShort > 0 {
            let boost = minShortEdge / currentShort
            rawW *= boost
            rawH *= boost
        }

        let maxLongEdge = InteractionTuning.Reconcile.maxLongEdgePx
        let minLongEdge = InteractionTuning.Reconcile.minLongEdgePx
        let longEdge = max(rawW, rawH)
        if longEdge > maxLongEdge {
            let factor = maxLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        } else if longEdge < minLongEdge, longEdge > 0 {
            let factor = minLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        }

        let alignedW = UInt32(max(640, min(3840, (Int(rawW.rounded()) / 4) * 4)))
        let alignedH = UInt32(max(480, min(2400, (Int(rawH.rounded()) / 4) * 4)))
        return TargetResolution(width: alignedW, height: alignedH, scaleFactor: scale)
    }

    public static func isConverged(actualWidth: Int, actualHeight: Int, desired: TargetResolution) -> Bool {
        let tol = InteractionTuning.Reconcile.convergenceTolerancePx
        return abs(actualWidth - Int(desired.width)) <= tol
            && abs(actualHeight - Int(desired.height)) <= tol
    }
}
