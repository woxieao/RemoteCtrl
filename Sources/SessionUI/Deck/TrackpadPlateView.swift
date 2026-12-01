import UIKit

/// Machine-authentic precision laptop trackpad plate with distinct tactile textures
/// (ThinkPad dotted grip matrix, Subor Famicom cartridge grid, MacBook CNC diamond-cut glass,
/// IBM industrial recess, Macintosh 1984 putty double-bezel) and live fingertip halos.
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

        let insetRect = bounds.insetBy(dx: 2.0, dy: 1.5)
        let cornerRadius: CGFloat = switch theme.trackpadStyle {
        case .ibmIndustrial, .suborCartridge: 8.0
        case .macBookGlass: 12.0
        default: 11.0
        }
        let path = UIBezierPath(roundedRect: insetRect, cornerRadius: cornerRadius)

        ctx.saveGState()
        theme.trackpadPlateFill.uiColor.setFill()
        path.fill()

        ctx.addPath(path.cgPath)
        ctx.clip()

        drawSurfaceTexture(in: ctx, rect: insetRect)

        // Inner top recess shadow for tactile depth
        let recessColors = [
            UIColor.black.withAlphaComponent(0.24).cgColor,
            UIColor.clear.cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: recessColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: insetRect.midX, y: insetRect.minY),
                end: CGPoint(x: insetRect.midX, y: insetRect.minY + 8.0),
                options: []
            )
        }
        ctx.restoreGState()

        // Outer bezel / diamond-cut chamfer
        if theme.trackpadStyle == .macBookGlass {
            UIColor.white.withAlphaComponent(0.70).setStroke()
            let outerChamfer = UIBezierPath(roundedRect: insetRect.insetBy(dx: -0.6, dy: -0.6), cornerRadius: cornerRadius + 0.6)
            outerChamfer.lineWidth = 1.0
            outerChamfer.stroke()
        } else if theme.trackpadStyle == .macintoshPutty || theme.trackpadStyle == .ibmIndustrial {
            let innerFrame = UIBezierPath(roundedRect: insetRect.insetBy(dx: 3.5, dy: 3.5), cornerRadius: max(4, cornerRadius - 3))
            UIColor.black.withAlphaComponent(0.16).setStroke()
            innerFrame.lineWidth = 0.8
            innerFrame.stroke()
        }

        (isDragHighlighted ? theme.trackpadBorderDrag.uiColor : theme.trackpadBorderIdle.uiColor).setStroke()
        path.lineWidth = isDragHighlighted ? 2.0 : 1.2
        path.stroke()

        // Center alignment pip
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
            baseTint.withAlphaComponent(haloMode == .normal ? 0.12 : 0.18).setFill()
            UIBezierPath(ovalIn: haloRect).fill()

            baseTint.withAlphaComponent(haloMode == .normal ? 0.30 : 0.48).setStroke()
            let ringPath = UIBezierPath(ovalIn: haloRect.insetBy(dx: 6, dy: 6))
            ringPath.lineWidth = 1.1
            ringPath.stroke()
            ctx.restoreGState()
        }
    }

    private func drawSurfaceTexture(in ctx: CGContext, rect: CGRect) {
        switch theme.trackpadStyle {
        case .thinkPadDotted:
            // Classic ThinkPad X220 bumpy tactile dot grid
            let step: CGFloat = 10.0
            UIColor.white.withAlphaComponent(0.08).setFill()
            var y = rect.minY + 8
            while y < rect.maxY - 6 {
                var x = rect.minX + 8
                while x < rect.maxX - 6 {
                    ctx.fillEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
                    x += step
                }
                y += step
            }

        case .suborCartridge:
            // SB-486D learning screen blue grid + signature orange-yellow cartridge top trim
            UIColor(red: 0.08, green: 0.30, blue: 0.68, alpha: 0.10).setStroke()
            ctx.setLineWidth(0.6)
            let step: CGFloat = 16.0
            var x = rect.minX + step
            while x < rect.maxX {
                ctx.move(to: CGPoint(x: x, y: rect.minY))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
                x += step
            }
            var y = rect.minY + step
            while y < rect.maxY {
                ctx.move(to: CGPoint(x: rect.minX, y: y))
                ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
                y += step
            }
            ctx.strokePath()
            // Signature bright orange-yellow cartridge stripe along the top edge
            UIColor(red: 0.98, green: 0.58, blue: 0.05, alpha: 0.92).setFill()
            ctx.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 3.5))

        case .macBookGlass:
            // Angled subtle frosted glass specular sheen
            let glassColors = [
                UIColor.white.withAlphaComponent(0.26).cgColor,
                UIColor.clear.cgColor,
                UIColor.black.withAlphaComponent(0.08).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glassColors, locations: [0.0, 0.45, 1.0]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: rect.minX, y: rect.minY),
                    end: CGPoint(x: rect.maxX, y: rect.maxY),
                    options: []
                )
            }

        case .ibmIndustrial:
            let step: CGFloat = 12.0
            UIColor.black.withAlphaComponent(0.07).setFill()
            var y = rect.minY + 8
            while y < rect.maxY - 6 {
                var x = rect.minX + 8
                while x < rect.maxX - 6 {
                    ctx.fill(CGRect(x: x, y: y, width: 1.5, height: 1.5))
                    x += step
                }
                y += step
            }

        case .anodizedMatte, .macintoshPutty:
            let sheen = [
                UIColor.white.withAlphaComponent(0.07).cgColor,
                UIColor.clear.cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: sheen, locations: [0.0, 1.0]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: rect.midX, y: rect.minY),
                    end: CGPoint(x: rect.midX, y: rect.maxY),
                    options: []
                )
            }
        }
    }
}
