import CoreGraphics
import Foundation
import Observation

/// Smooth spring camera supporting 100% Aspect-Fit desktop overview plus manual pinch-zoom and two-finger pan.
@MainActor
@Observable
public final class ViewportCamera {
    public private(set) var scale: CGFloat = 1.0
    public private(set) var center: CGPoint = CGPoint(x: 0.5, y: 0.5)

    public var targetScale: CGFloat = 1.0
    public var targetCenter: CGPoint = CGPoint(x: 0.5, y: 0.5)
    public var desktopSize: CGSize = CGSize(width: 1920, height: 1200)

    private let springStiffness: CGFloat = 160.0
    private let springDamping: CGFloat = 24.0
    private var velocityScale: CGFloat = 0.0
    private var velocityX: CGFloat = 0.0
    private var velocityY: CGFloat = 0.0

    public init() {}

    public func resetOverview() {
        targetScale = 1.0
        targetCenter = CGPoint(x: 0.5, y: 0.5)
    }

    public func snapToOverviewIfNearNormal() {
        if targetScale < 1.04 {
            resetOverview()
        }
    }

    /// Smoothly pushes the zoomed viewport when the trackpad cursor enters the outer `edgeMarginFraction`
    /// (default 8%) border of the visible window, letting the 120Hz spring follow the cursor naturally.
    public func followCursorEdgePush(remotePoint: CGPoint, edgeMarginFraction: CGFloat = 0.08) {
        guard targetScale > 1.05, desktopSize.width > 1, desktopSize.height > 1 else { return }
        let nx = max(0, min(1, remotePoint.x / desktopSize.width))
        let ny = max(0, min(1, remotePoint.y / desktopSize.height))

        let halfSpan = min(0.5, 0.5 / max(targetScale, 1.0))
        let margin = halfSpan * 2.0 * min(max(edgeMarginFraction, 0.02), 0.25)

        var next = targetCenter
        let minSafeX = targetCenter.x - halfSpan + margin
        let maxSafeX = targetCenter.x + halfSpan - margin
        if nx < minSafeX {
            next.x -= (minSafeX - nx)
        } else if nx > maxSafeX {
            next.x += (nx - maxSafeX)
        }

        let minSafeY = targetCenter.y - halfSpan + margin
        let maxSafeY = targetCenter.y + halfSpan - margin
        if ny < minSafeY {
            next.y -= (minSafeY - ny)
        } else if ny > maxSafeY {
            next.y += (ny - maxSafeY)
        }

        targetCenter = clampedCenter(next, forScale: targetScale)
    }

    public func applyManualPan(deltaNormalized: CGPoint) {
        guard targetScale > 1.01 else { return }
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
        let nextScale = max(1.0, min(4.0, targetScale * scaleMultiplier))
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
