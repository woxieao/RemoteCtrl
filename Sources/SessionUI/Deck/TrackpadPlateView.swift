import UIKit

/// Matte precision laptop trackpad visual plate with live fingertip halos.
@MainActor
final class TrackpadPlateView: UIView {
    private var touchPoints: [CGPoint] = []
    private var haloMode: TrackpadHaloStyle = .normal
    private var isDragHighlighted: Bool = false
    private var showGestureHint: Bool = false
    private var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        clipsToBounds = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func applyTheme(_ next: DeckTheme) {
        guard theme.id != next.id else { return }
        theme = next
        setNeedsDisplay()
    }

    func setDragHighlighted(_ highlighted: Bool) {
        guard isDragHighlighted != highlighted else { return }
        isDragHighlighted = highlighted
        setNeedsDisplay()
    }

    func setShowGestureHint(_ show: Bool) {
        guard showGestureHint != show else { return }
        showGestureHint = show
        setNeedsDisplay()
    }

    func updateTouchPoints(_ points: [CGPoint], mode: TrackpadHaloStyle) {
        self.touchPoints = points
        self.haloMode = mode
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 12, bounds.height > 12 else { return }

        let insetRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = UIBezierPath(roundedRect: insetRect, cornerRadius: 14)

        theme.trackpadPlateFill.uiColor.setFill()
        path.fill()

        (isDragHighlighted ? theme.trackpadBorderDrag.uiColor : theme.trackpadBorderIdle.uiColor).setStroke()
        path.lineWidth = isDragHighlighted ? 1.8 : 1.0
        path.stroke()

        let dotRect = CGRect(x: bounds.midX - 2.5, y: bounds.midY - 2.5, width: 5, height: 5)
        theme.trackpadCenterDot.uiColor.setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        if showGestureHint && touchPoints.isEmpty && bounds.height >= 120 {
            let hint = L10n.t(
                zh: "轻点左键 · 长按右键 · 边滑边点 · 双指滚动/本地缩放 · 三指切窗",
                en: "Tap Left · Hold Right · Slide+Click · 2F Scroll/Zoom · 3F Switch"
            ) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: theme.trackpadHintText.uiColor
            ]
            let size = hint.size(withAttributes: attrs)
            hint.draw(
                at: CGPoint(x: bounds.midX - size.width * 0.5, y: bounds.maxY - size.height - 10),
                withAttributes: attrs
            )
        }

        for pt in touchPoints {
            let haloRadius: CGFloat = (haloMode == .normal) ? 26 : 22
            let haloRect = CGRect(
                x: pt.x - haloRadius,
                y: pt.y - haloRadius,
                width: haloRadius * 2,
                height: haloRadius * 2
            )
            let baseTint: UIColor = switch haloMode {
            case .normal: .white
            case .scroll: .systemCyan
            case .pinchZoom: .systemMint
            case .threeFinger: .systemIndigo
            }
            ctx.saveGState()
            baseTint.withAlphaComponent(haloMode == .normal ? 0.10 : 0.16).setFill()
            UIBezierPath(ovalIn: haloRect).fill()

            baseTint.withAlphaComponent(haloMode == .normal ? 0.26 : 0.42).setStroke()
            let ringPath = UIBezierPath(ovalIn: haloRect.insetBy(dx: 6, dy: 6))
            ringPath.lineWidth = 1.0
            ringPath.stroke()
            ctx.restoreGState()
        }
    }
}
