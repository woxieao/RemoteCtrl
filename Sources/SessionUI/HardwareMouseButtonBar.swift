import SwiftUI
import UIKit

/// Hardware-styled 3-segment laptop mouse bar sculpted per machine skin:
/// - ThinkPad X220: Iconic red-stripe L/R buttons flanking a cobalt-blue dotted center scroll/mode button
/// - Subor SB-2000: Famicom gamepad glossy burgundy A / B buttons flanking a recessed rubber SELECT pill
/// - IBM Model M / Macintosh 1984: Heavy 4-slope 3D beveled mechanical micro-switch paddles
/// - CNC Obsidian / MacBook Pro: Precision anodized metal chamfered hardware bar
public struct HardwareMouseButtonBar: UIViewRepresentable {
    public let pointer: PointerController
    public let isTrackpadMode: Bool
    public let compact: Bool
    public var theme: DeckTheme = DeckTheme.preset(for: .modernDark)
    public let onToggleTrackpad: () -> Void

    public init(
        pointer: PointerController,
        isTrackpadMode: Bool,
        compact: Bool,
        theme: DeckTheme = DeckTheme.preset(for: .modernDark),
        onToggleTrackpad: @escaping () -> Void
    ) {
        self.pointer = pointer
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.theme = theme
        self.onToggleTrackpad = onToggleTrackpad
    }

    public func makeUIView(context: Context) -> HardwareMouseButtonBarUIView {
        HardwareMouseButtonBarUIView(
            pointer: pointer,
            isTrackpadMode: isTrackpadMode,
            compact: compact,
            theme: theme,
            onToggleTrackpad: onToggleTrackpad
        )
    }

    public func updateUIView(_ uiView: HardwareMouseButtonBarUIView, context: Context) {
        uiView.onToggleTrackpad = onToggleTrackpad
        uiView.updateState(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld,
            isTrackpadMode: isTrackpadMode,
            compact: compact,
            theme: theme
        )
    }
}

@MainActor
public final class HardwareMouseButtonBarUIView: UIView {
    private enum Segment {
        case mouse(PointerButton)
        case centerToggle
    }

    private let pointer: PointerController
    public var onToggleTrackpad: () -> Void

    private let leftPane = LaptopHardwareKeyView(side: .left)
    private let rightPane = LaptopHardwareKeyView(side: .right)
    private let centerPane = UIView()
    private let centerTopStripe = UIView()
    private let centerPill = UIView()
    private let centerStack = UIStackView()
    private let centerIcon = UIImageView()
    private let centerLabel = UILabel()
    private let leftSeam = UIView()
    private let rightSeam = UIView()

    private var activeTouches: [ObjectIdentifier: Segment] = [:]
    private var isTrackpadMode: Bool
    private var compact: Bool
    private var isCenterPressed: Bool = false
    private var theme: DeckTheme

    public init(
        pointer: PointerController,
        isTrackpadMode: Bool,
        compact: Bool,
        theme: DeckTheme,
        onToggleTrackpad: @escaping () -> Void
    ) {
        self.pointer = pointer
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.theme = theme
        self.onToggleTrackpad = onToggleTrackpad
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        isOpaque = true
        clipsToBounds = true
        backgroundColor = theme.mouseBarBase.uiColor

        leftPane.isUserInteractionEnabled = false
        rightPane.isUserInteractionEnabled = false
        centerPane.isUserInteractionEnabled = false
        leftSeam.isUserInteractionEnabled = false
        rightSeam.isUserInteractionEnabled = false

        addSubview(leftPane)
        addSubview(rightPane)
        addSubview(centerPane)
        addSubview(leftSeam)
        addSubview(rightSeam)

        centerTopStripe.isUserInteractionEnabled = false
        centerTopStripe.layer.cornerRadius = 1.5
        centerPane.addSubview(centerTopStripe)

        centerPill.layer.cornerRadius = 8
        centerPill.layer.borderWidth = 0.8
        centerPill.isUserInteractionEnabled = false
        centerPane.addSubview(centerPill)

        centerStack.axis = .horizontal
        centerStack.alignment = .center
        centerStack.spacing = 4
        centerStack.isUserInteractionEnabled = false
        centerStack.translatesAutoresizingMaskIntoConstraints = false
        centerPill.addSubview(centerStack)

        centerIcon.contentMode = .scaleAspectFit
        centerStack.addArrangedSubview(centerIcon)

        centerLabel.font = .systemFont(ofSize: 10.5, weight: .bold)
        centerStack.addArrangedSubview(centerLabel)

        NSLayoutConstraint.activate([
            centerStack.centerXAnchor.constraint(equalTo: centerPill.centerXAnchor),
            centerStack.centerYAnchor.constraint(equalTo: centerPill.centerYAnchor)
        ])

        refreshVisuals(leftPressed: pointer.isLeftButtonHeld, rightPressed: pointer.isRightButtonHeld)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let seamW: CGFloat = 1.5

        let centerW: CGFloat = isTrackpadMode
            ? min(56, max(44, w * 0.14))
            : min(94, max(76, w * 0.24))
        let sideW = max(1, (w - centerW - seamW * 2) * 0.5)

        leftPane.frame = CGRect(x: 0, y: 0, width: sideW, height: h)
        leftSeam.frame = CGRect(x: sideW, y: 4, width: seamW, height: max(0, h - 8))
        centerPane.frame = CGRect(x: sideW + seamW, y: 0, width: centerW, height: h)
        rightSeam.frame = CGRect(x: sideW + seamW + centerW, y: 4, width: seamW, height: max(0, h - 8))
        rightPane.frame = CGRect(x: sideW + seamW * 2 + centerW, y: 0, width: sideW, height: h)

        let stripeW = min(centerW * 0.55, 34)
        centerTopStripe.frame = CGRect(x: (centerW - stripeW) * 0.5, y: 3.0, width: stripeW, height: 3.0)

        let pillInsetH: CGFloat = isTrackpadMode ? 4 : 6
        let pillTop: CGFloat = (theme.mouseBarStyle == .thinkPadTriBar) ? 8 : 5
        let pillBottom: CGFloat = 5
        centerPill.frame = CGRect(
            x: pillInsetH,
            y: pillTop,
            width: max(12, centerW - pillInsetH * 2),
            height: max(16, h - pillTop - pillBottom)
        )
    }

    public func updateState(
        leftPressed: Bool,
        rightPressed: Bool,
        isTrackpadMode: Bool,
        compact: Bool,
        theme: DeckTheme
    ) {
        let modeChanged = (self.isTrackpadMode != isTrackpadMode) || (self.theme.mouseBarStyle != theme.mouseBarStyle)
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.theme = theme
        if modeChanged {
            setNeedsLayout()
            UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.layoutIfNeeded()
            }
        }
        refreshVisuals(leftPressed: leftPressed, rightPressed: rightPressed)
    }

    private func refreshVisuals(leftPressed: Bool, rightPressed: Bool) {
        backgroundColor = theme.mouseBarBase.uiColor
        leftSeam.backgroundColor = theme.mouseSeam.uiColor
        rightSeam.backgroundColor = theme.mouseSeam.uiColor

        leftPane.applyTheme(theme)
        rightPane.applyTheme(theme)
        leftPane.isPressed = leftPressed
        rightPane.isPressed = rightPressed

        // Signature center top accent stripe (ThinkPad cobalt blue middle bar / Subor gold bar)
        switch theme.mouseBarStyle {
        case .thinkPadTriBar:
            centerTopStripe.isHidden = false
            centerTopStripe.backgroundColor = UIColor(red: 0.14, green: 0.50, blue: 0.96, alpha: 0.96)
        case .suborGamepad:
            centerTopStripe.isHidden = false
            centerTopStripe.backgroundColor = UIColor(red: 0.90, green: 0.72, blue: 0.24, alpha: 0.92)
        default:
            centerTopStripe.isHidden = true
        }

        // Consistent toggle semantics: always shows the trackpad icon; highlighted accent means Trackpad mode is active
        let symName = isTrackpadMode ? "rectangle.and.hand.point.up.left.fill" : "rectangle.and.hand.point.up.left"
        let tint: UIColor
        if theme.mouseBarStyle == .suborGamepad {
            tint = isTrackpadMode
                ? UIColor(red: 1.0, green: 0.88, blue: 0.42, alpha: 1.0)
                : UIColor(red: 0.96, green: 0.94, blue: 0.88, alpha: 0.95)
        } else {
            tint = isTrackpadMode
                ? theme.keyFnAccent.uiColor
                : theme.topBarForeground.uiColor
        }

        let symConfig = UIImage.SymbolConfiguration(pointSize: compact ? 11.0 : 12.5, weight: .semibold)
        centerIcon.image = UIImage(systemName: symName, withConfiguration: symConfig)
        centerIcon.tintColor = tint

        if isTrackpadMode {
            centerLabel.isHidden = true
            centerLabel.text = nil
        } else {
            centerLabel.isHidden = false
            if theme.mouseBarStyle == .suborGamepad {
                centerLabel.text = "SELECT"
                centerLabel.font = .monospacedSystemFont(ofSize: 9.5, weight: .black)
            } else {
                centerLabel.text = L10n.t(zh: "触控", en: "Pad", ja: "パッド", ko: "패드")
                centerLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
            }
            centerLabel.textColor = tint
        }

        if theme.mouseBarStyle == .suborGamepad {
            centerPill.layer.cornerRadius = 11
            centerPill.backgroundColor = isCenterPressed
                ? UIColor(red: 0.28, green: 0.28, blue: 0.30, alpha: 1.0)
                : UIColor(red: 0.13, green: 0.13, blue: 0.15, alpha: 1.0)
            centerPill.layer.borderColor = UIColor(red: 0.90, green: 0.72, blue: 0.24, alpha: isTrackpadMode ? 0.95 : 0.48).cgColor
        } else if isCenterPressed {
            centerPill.layer.cornerRadius = 8
            centerPill.backgroundColor = theme.topBarPillFill.uiColor.withAlphaComponent(0.28)
            centerPill.layer.borderColor = theme.topBarDivider.uiColor.cgColor
        } else if isTrackpadMode {
            centerPill.layer.cornerRadius = 8
            centerPill.backgroundColor = theme.keyFnAccent.uiColor.withAlphaComponent(0.20)
            centerPill.layer.borderColor = theme.keyFnAccent.uiColor.withAlphaComponent(0.55).cgColor
        } else {
            centerPill.layer.cornerRadius = 8
            centerPill.backgroundColor = theme.topBarPillFill.uiColor
            centerPill.layer.borderColor = theme.topBarDivider.uiColor.cgColor
        }
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let centerHit = centerPane.frame
        for touch in touches {
            let loc = touch.location(in: self)
            let id = ObjectIdentifier(touch)
            if loc.x < centerHit.minX {
                activeTouches[id] = .mouse(.left)
                pointer.pressPhysicalButton(.left)
            } else if loc.x > centerHit.maxX {
                activeTouches[id] = .mouse(.right)
                pointer.pressPhysicalButton(.right)
            } else {
                activeTouches[id] = .centerToggle
                isCenterPressed = true
            }
        }
        syncHighlight()
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: false)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: true)
    }

    private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
        var shouldToggleMode = false
        for touch in touches {
            guard let seg = activeTouches.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            switch seg {
            case let .mouse(button):
                pointer.releasePhysicalButton(button)
            case .centerToggle:
                let loc = touch.location(in: self)
                if !cancelled && centerPane.frame.insetBy(dx: -12, dy: -12).contains(loc) {
                    shouldToggleMode = true
                }
            }
        }
        isCenterPressed = activeTouches.values.contains {
            if case .centerToggle = $0 { return true }
            return false
        }
        syncHighlight()

        if shouldToggleMode {
            HapticFeedback.modeSwitch()
            onToggleTrackpad()
        }
    }

    private func syncHighlight() {
        refreshVisuals(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld
        )
    }
}

// MARK: - Machine-Specific 3D Physical Mouse Key View

@MainActor
private final class LaptopHardwareKeyView: UIView {
    enum Side {
        case left
        case right
    }

    let side: Side
    var isPressed: Bool = false {
        didSet {
            if oldValue != isPressed {
                setNeedsDisplay()
            }
        }
    }

    private var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    func applyTheme(_ next: DeckTheme) {
        guard theme.id != next.id else { return }
        theme = next
        setNeedsDisplay()
    }

    init(side: Side) {
        self.side = side
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 8, bounds.height > 8 else { return }

        switch theme.mouseBarStyle {
        case .thinkPadTriBar:
            drawThinkPadMouseButton(in: ctx)
        case .suborGamepad:
            drawSuborGamepadButton(in: ctx)
        case .mechanicalBevel:
            drawMechanicalBevelButton(in: ctx)
        case .sleekCNC:
            drawSleekCNCButton(in: ctx)
        }
    }

    /// Signature ThinkPad X220 TrackPoint left/right button with bold crimson top stripe.
    private func drawThinkPadMouseButton(in ctx: CGContext) {
        let travel: CGFloat = isPressed ? 1.4 : 0.0
        let inset = bounds.insetBy(dx: 2.0, dy: 2.5).offsetBy(dx: 0, dy: travel * 0.5)
        let path = UIBezierPath(roundedRect: inset, cornerRadius: 6.5)

        if !isPressed {
            UIColor.black.withAlphaComponent(0.60).setFill()
            UIBezierPath(roundedRect: inset.offsetBy(dx: 0, dy: 1.6), cornerRadius: 6.5).fill()
        }

        ctx.saveGState()
        ctx.addPath(path.cgPath)
        ctx.clip()

        let colors = [
            (isPressed ? theme.mouseKeyPressedTop : theme.mouseKeyIdleTop).uiColor.cgColor,
            (isPressed ? theme.mouseKeyPressedBottom : theme.mouseKeyIdleBottom).uiColor.cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: inset.midX, y: inset.minY),
                end: CGPoint(x: inset.midX, y: inset.maxY),
                options: []
            )
        }

        // Bold iconic ThinkPad crimson top accent stripe!
        let stripeW = min(inset.width * 0.62, 74)
        let stripeRect = CGRect(x: inset.midX - stripeW * 0.5, y: inset.minY + 2.5, width: stripeW, height: 3.2)
        UIColor(red: 0.90, green: 0.13, blue: 0.10, alpha: isPressed ? 0.72 : 0.98).setFill()
        UIBezierPath(roundedRect: stripeRect, cornerRadius: 1.6).fill()

        ctx.restoreGState()

        UIColor.white.withAlphaComponent(isPressed ? 0.05 : 0.12).setStroke()
        path.lineWidth = 0.7
        path.stroke()
    }

    /// Famicom Subor SB-2000 glossy burgundy gamepad A / B physical button!
    private func drawSuborGamepadButton(in ctx: CGContext) {
        let travel: CGFloat = isPressed ? 1.8 : 0.0
        let well = bounds.insetBy(dx: 3.0, dy: 3.0)
        // Gold-rimmed black controller bezel socket
        UIColor(red: 0.90, green: 0.72, blue: 0.24, alpha: 0.55).setStroke()
        let wellPath = UIBezierPath(roundedRect: well, cornerRadius: 8.5)
        wellPath.lineWidth = 1.0
        wellPath.stroke()

        let btnRect = well.insetBy(dx: 2.5, dy: 2.5).offsetBy(dx: 0, dy: travel * 0.5)
        let btnPath = UIBezierPath(roundedRect: btnRect, cornerRadius: 7.0)

        if !isPressed {
            UIColor.black.withAlphaComponent(0.65).setFill()
            UIBezierPath(roundedRect: btnRect.offsetBy(dx: 0, dy: 2.0), cornerRadius: 7.0).fill()
        }

        ctx.saveGState()
        ctx.addPath(btnPath.cgPath)
        ctx.clip()

        let colors = [
            (isPressed ? theme.mouseKeyPressedTop : theme.mouseKeyIdleTop).uiColor.cgColor,
            (isPressed ? theme.mouseKeyPressedBottom : theme.mouseKeyIdleBottom).uiColor.cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: btnRect.midX, y: btnRect.minY),
                end: CGPoint(x: btnRect.midX, y: btnRect.maxY),
                options: []
            )
        }

        // Glossy Famicom button top specular gleam
        if !isPressed {
            UIColor.white.withAlphaComponent(0.28).setFill()
            ctx.fill(CGRect(x: btnRect.minX + 6, y: btnRect.minY + 1.5, width: btnRect.width - 12, height: 2.2))
        }
        ctx.restoreGState()

        // Vintage gold "A" / "B" gamepad badge on the outer side
        let tag = (side == .left) ? "A · L" : "B · R"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 10.5, weight: .black),
            .foregroundColor: UIColor(red: 1.0, green: 0.90, blue: 0.56, alpha: isPressed ? 0.65 : 0.92)
        ]
        let ns = tag as NSString
        let sz = ns.size(withAttributes: attrs)
        ns.draw(at: CGPoint(x: btnRect.midX - sz.width * 0.5, y: btnRect.midY - sz.height * 0.5), withAttributes: attrs)
    }

    /// Heavy 4-slope 3D beveled mechanical switch button (IBM Model M / Macintosh 1984).
    private func drawMechanicalBevelButton(in ctx: CGContext) {
        let inset = bounds.insetBy(dx: 2.0, dy: 2.5)
        let path = UIBezierPath(roundedRect: inset, cornerRadius: 5.0)

        let topFace = inset.insetBy(dx: 3.0, dy: 3.0).offsetBy(dx: 0, dy: isPressed ? 1.2 : -0.6)
        let baseColor = (isPressed ? theme.mouseKeyPressedTop : theme.mouseKeyIdleTop).uiColor

        ctx.saveGState()
        ctx.addPath(path.cgPath)
        ctx.clip()

        // Classic 3D Win95/IBM raised bevel (inverts when pressed!)
        let lightEdge = UIColor.white.withAlphaComponent(isPressed ? 0.12 : 0.80)
        let darkEdge = UIColor.black.withAlphaComponent(isPressed ? 0.45 : 0.34)
        baseColor.setFill()
        ctx.fill(inset)

        // Top & left edge
        (isPressed ? darkEdge : lightEdge).setFill()
        ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: inset.width, height: 2.6))
        ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: 2.6, height: inset.height))

        // Bottom & right edge
        (isPressed ? lightEdge : darkEdge).setFill()
        ctx.fill(CGRect(x: inset.minX, y: inset.maxY - 2.6, width: inset.width, height: 2.6))
        ctx.fill(CGRect(x: inset.maxX - 2.6, y: inset.minY, width: 2.6, height: inset.height))

        // Top face
        UIBezierPath(roundedRect: topFace, cornerRadius: 3.0).fill()
        baseColor.setFill()
        UIBezierPath(roundedRect: topFace, cornerRadius: 3.0).fill()
        ctx.restoreGState()

        UIColor.black.withAlphaComponent(0.32).setStroke()
        path.lineWidth = 0.8
        path.stroke()
    }

    /// Sleek CNC anodized aluminum / obsidian chamfered mouse key.
    private func drawSleekCNCButton(in ctx: CGContext) {
        let travel: CGFloat = isPressed ? 1.0 : 0.0
        let inset = bounds.insetBy(dx: 1.8, dy: 2.2).offsetBy(dx: 0, dy: travel * 0.5)
        let path = UIBezierPath(roundedRect: inset, cornerRadius: 8.0)

        if !isPressed {
            UIColor.black.withAlphaComponent(0.32).setFill()
            UIBezierPath(roundedRect: inset.offsetBy(dx: 0, dy: 1.4), cornerRadius: 8.0).fill()
        }

        ctx.saveGState()
        ctx.addPath(path.cgPath)
        ctx.clip()

        let colors = [
            (isPressed ? theme.mouseKeyPressedTop : theme.mouseKeyIdleTop).uiColor.cgColor,
            (isPressed ? theme.mouseKeyPressedBottom : theme.mouseKeyIdleBottom).uiColor.cgColor
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: inset.midX, y: inset.minY),
                end: CGPoint(x: inset.midX, y: inset.maxY),
                options: []
            )
        }

        if isPressed {
            UIColor.black.withAlphaComponent(0.30).setFill()
            ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: inset.width, height: 2.0))
        } else {
            theme.mouseKeyBevelHighlight.uiColor.setFill()
            ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: inset.width, height: 1.1))
        }

        let stripW = min(inset.width * 0.34, 42)
        let stripRect = CGRect(x: inset.midX - stripW * 0.5, y: inset.midY - 1.1, width: stripW, height: 2.2)
        theme.mouseKeyAccentStrip.uiColor.withAlphaComponent(isPressed ? 0.55 : 0.90).setFill()
        UIBezierPath(roundedRect: stripRect, cornerRadius: 1.1).fill()

        ctx.restoreGState()

        UIColor.black.withAlphaComponent(0.24).setStroke()
        path.lineWidth = 0.65
        path.stroke()
    }
}
