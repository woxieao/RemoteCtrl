import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
public final class ViewportCamera {
    // Current animated camera state (normalized desktop coordinates [0, 1])
    public private(set) var scale: CGFloat = 1.0
    public private(set) var center: CGPoint = CGPoint(x: 0.5, y: 0.5)

    // Target camera state
    public var targetScale: CGFloat = 1.0
    public var targetCenter: CGPoint = CGPoint(x: 0.5, y: 0.5)

    // Bottom occluded fraction (0..0.65) when system keyboard covers bottom of a standard iPhone screen
    public var bottomOccludedFraction: CGFloat = 0.0

    // Tuning parameters (auto-zoom disabled by default until explicitly enabled)
    public var focusZoomScale: CGFloat = 2.1
    public var deadzoneRatio: CGFloat = 0.50
    public var springStiffness: CGFloat = 160.0
    public var springDamping: CGFloat = 24.0
    public var isAutoFocusEnabled: Bool = false
    public private(set) var isManualOverride: Bool = false

    // Desktop dimensions
    public var desktopSize: CGSize = CGSize(width: 1920, height: 1200)

    // Spring velocities
    private var velocityScale: CGFloat = 0.0
    private var velocityX: CGFloat = 0.0
    private var velocityY: CGFloat = 0.0

    public init() {}

    public func resetOverview() {
        isManualOverride = false
        targetScale = 1.0
        targetCenter = CGPoint(x: 0.5, y: 0.5)
    }

    public func focusOn(remotePoint: CGPoint, desiredScale: CGFloat? = nil, force: Bool = false) {
        guard isAutoFocusEnabled || force else { return }
        guard !isManualOverride || force else { return }
        guard desktopSize.width > 0, desktopSize.height > 0 else { return }

        if force {
            isManualOverride = false
        }

        let normPoint = CGPoint(
            x: max(0, min(1, remotePoint.x / desktopSize.width)),
            y: max(0, min(1, remotePoint.y / desktopSize.height))
        )

        let nextScale = max(1.0, min(4.5, desiredScale ?? focusZoomScale))

        // Offset camera center downward slightly when bottom keyboard covers screen so the focused
        // input box rises into the center of the unobstructed upper region.
        let occlusionShiftY = (bottomOccludedFraction * 0.5) / max(nextScale, 1.0)
        let desiredCenter = CGPoint(x: normPoint.x, y: normPoint.y + occlusionShiftY)

        // Deadzone check to prevent per-keystroke micro-jitter
        if !force && abs(targetScale - nextScale) < 0.05 && nextScale > 1.05 {
            let visibleW = 1.0 / nextScale
            let visibleH = (1.0 - bottomOccludedFraction) / nextScale
            let halfSafeW = visibleW * deadzoneRatio * 0.5
            let halfSafeH = visibleH * deadzoneRatio * 0.5
            let dx = abs(desiredCenter.x - targetCenter.x)
            let dy = abs(desiredCenter.y - targetCenter.y)
            if dx <= halfSafeW && dy <= halfSafeH {
                return
            }
        }

        targetScale = nextScale
        targetCenter = clampedCenter(desiredCenter, forScale: nextScale)
    }

    public func applyManualPan(deltaNormalized: CGPoint) {
        isManualOverride = true
        let next = CGPoint(
            x: targetCenter.x - deltaNormalized.x / max(scale, 1.0),
            y: targetCenter.y - deltaNormalized.y / max(scale, 1.0)
        )
        let clamped = clampedCenter(next, forScale: targetScale)
        targetCenter = clamped
        center = clamped
        velocityX = 0
        velocityY = 0
    }

    public func applyManualZoom(scaleMultiplier: CGFloat, anchorNormalized: CGPoint) {
        isManualOverride = true
        let nextScale = max(1.0, min(5.0, targetScale * scaleMultiplier))
        let clamped = clampedCenter(
            CGPoint(
                x: targetCenter.x + (anchorNormalized.x - 0.5) * (1.0 / targetScale - 1.0 / nextScale),
                y: targetCenter.y + (anchorNormalized.y - 0.5) * (1.0 / targetScale - 1.0 / nextScale)
            ),
            forScale: nextScale
        )
        targetScale = nextScale
        scale = nextScale
        targetCenter = clamped
        center = clamped
        velocityScale = 0
        velocityX = 0
        velocityY = 0
    }

    public func resumeAutoFocus() {
        isManualOverride = false
    }

    public func step(dt rawDT: CFTimeInterval) {
        let dt = CGFloat(min(max(rawDT, 1.0 / 240.0), 1.0 / 30.0))

        let accS = (targetScale - scale) * springStiffness - velocityScale * springDamping
        velocityScale += accS * dt
        scale = max(1.0, scale + velocityScale * dt)

        let accX = (targetCenter.x - center.x) * springStiffness - velocityX * springDamping
        velocityX += accX * dt

        let accY = (targetCenter.y - center.y) * springStiffness - velocityY * springDamping
        velocityY += accY * dt

        center = clampedCenter(
            CGPoint(x: center.x + velocityX * dt, y: center.y + velocityY * dt),
            forScale: scale
        )
    }

    public func visibleUVRect(forViewSize viewSize: CGSize) -> CGRect {
        guard viewSize.width > 1, viewSize.height > 1,
              desktopSize.width > 1, desktopSize.height > 1 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }

        let viewAspect = viewSize.width / viewSize.height
        let desktopAspect = desktopSize.width / desktopSize.height

        var baseW: CGFloat = 1.0
        var baseH: CGFloat = 1.0
        if viewAspect > desktopAspect {
            baseW = viewAspect / desktopAspect
        } else {
            baseH = desktopAspect / viewAspect
        }

        let cropW = baseW / max(scale, 1.0)
        let cropH = baseH / max(scale, 1.0)

        let originX = center.x - cropW * 0.5
        let originY = center.y - cropH * 0.5
        return CGRect(x: originX, y: originY, width: cropW, height: cropH)
    }

    public func viewPointToRemote(_ point: CGPoint, in viewSize: CGSize) -> CGPoint {
        guard viewSize.width > 1, viewSize.height > 1 else { return .zero }
        let uvRect = visibleUVRect(forViewSize: viewSize)
        let nx = uvRect.origin.x + (point.x / viewSize.width) * uvRect.width
        let ny = uvRect.origin.y + (point.y / viewSize.height) * uvRect.height
        return CGPoint(
            x: max(0, min(desktopSize.width - 1, nx * desktopSize.width)),
            y: max(0, min(desktopSize.height - 1, ny * desktopSize.height))
        )
    }

    public func remotePointToView(_ remotePoint: CGPoint, in viewSize: CGSize) -> CGPoint {
        guard desktopSize.width > 1, desktopSize.height > 1 else { return .zero }
        let uvRect = visibleUVRect(forViewSize: viewSize)
        let nx = remotePoint.x / desktopSize.width
        let ny = remotePoint.y / desktopSize.height
        return CGPoint(
            x: ((nx - uvRect.origin.x) / max(uvRect.width, 1e-5)) * viewSize.width,
            y: ((ny - uvRect.origin.y) / max(uvRect.height, 1e-5)) * viewSize.height
        )
    }

    private func clampedCenter(_ raw: CGPoint, forScale s: CGFloat) -> CGPoint {
        let halfSpan = min(0.5, 0.5 / max(s, 1.0))
        return CGPoint(
            x: max(halfSpan, min(1.0 - halfSpan, raw.x)),
            y: max(halfSpan, min(1.0 - halfSpan, raw.y))
        )
    }
}
