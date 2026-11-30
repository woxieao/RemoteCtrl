import SwiftUI
import UIKit

/// Realistic laptop-style 3-segment hardware mouse bar supporting independent multi-touch:
/// - Textless tactile Left & Right physical laptop keys with sculpted top bevel, subtle hardware ridge & press depression.
/// - Center thumb toggle between Keyboard and Trackpad that narrows cleanly in pure Trackpad mode (>= 44pt hit target)
///   to give maximum width to the physical mouse buttons.
public struct HardwareMouseButtonBar: UIViewRepresentable {
    public let pointer: PointerController
    public let isTrackpadMode: Bool
    public var compact: Bool = false
    public var theme: DeckTheme = DeckTheme.preset(for: .modernDark)
    public let onToggleTrackpad: () -> Void

    public init(
        pointer: PointerController,
        isTrackpadMode: Bool,
        compact: Bool = false,
        theme: DeckTheme = DeckTheme.preset(for: .modernDark),
        onToggleTrackpad: @escaping () -> Void
    ) {
        self.pointer = pointer
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.theme = theme
        self.onToggleTrackpad = onToggleTrackpad
    }

    public func makeUIView(context: Context) -> MouseButtonPairView {
        MouseButtonPairView(
            pointer: pointer,
            isTrackpadMode: isTrackpadMode,
            compact: compact,
            theme: theme,
            onToggleTrackpad: onToggleTrackpad
        )
    }

    public func updateUIView(_ uiView: MouseButtonPairView, context: Context) {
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
public final class MouseButtonPairView: UIView {
    private enum SegmentTouch {
        case mouse(PointerButton)
        case centerToggle
    }

    private let pointer: PointerController
    public var onToggleTrackpad: () -> Void

    private let leftPane = LaptopHardwareKeyView(side: .left)
    private let centerPane = UIView()
    private let centerPill = UIView()
    private let rightPane = LaptopHardwareKeyView(side: .right)
    private let leftSeam = UIView()
    private let rightSeam = UIView()

    private let centerIcon = UIImageView()
    private let centerLabel = UILabel()
    private let centerStack = UIStackView()

    private var activeTouches: [ObjectIdentifier: SegmentTouch] = [:]
    private var isTrackpadMode: Bool
    private var compact: Bool
    private var theme: DeckTheme
    private var isCenterPressed: Bool = false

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
        backgroundColor = theme.mouseBarBase.uiColor

        centerPane.backgroundColor = .clear
        leftSeam.backgroundColor = theme.mouseSeam.uiColor
        rightSeam.backgroundColor = theme.mouseSeam.uiColor

        centerPill.layer.cornerRadius = compact ? 7 : 9
        centerPill.layer.cornerCurve = .continuous
        centerPill.layer.borderWidth = 0.8

        centerIcon.contentMode = .scaleAspectFit
        centerIcon.isUserInteractionEnabled = false
        centerLabel.font = .systemFont(ofSize: compact ? 11.0 : 12.0, weight: .semibold)
        centerLabel.isUserInteractionEnabled = false

        centerStack.axis = .horizontal
        centerStack.alignment = .center
        centerStack.spacing = compact ? 4 : 5
        centerStack.isUserInteractionEnabled = false
        centerStack.translatesAutoresizingMaskIntoConstraints = false
        centerStack.addArrangedSubview(centerIcon)
        centerStack.addArrangedSubview(centerLabel)

        for sub in [leftPane, centerPane, rightPane, leftSeam, rightSeam] {
            sub.isUserInteractionEnabled = false
            addSubview(sub)
        }
        centerPill.isUserInteractionEnabled = false
        centerPane.addSubview(centerPill)
        centerPill.addSubview(centerStack)

        NSLayoutConstraint.activate([
            centerStack.centerXAnchor.constraint(equalTo: centerPill.centerXAnchor),
            centerStack.centerYAnchor.constraint(equalTo: centerPill.centerYAnchor)
        ])

        refreshVisuals(leftPressed: false, rightPressed: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 10, h > 10 else { return }

        // In pure trackpad mode, narrow the center toggle to a compact 50pt pill (>= 44pt hit target)
        // so the realistic laptop left/right keys expand generously.
        let centerW: CGFloat = isTrackpadMode
            ? min(54, max(46, w * 0.14))
            : min(104, max(76, w * 0.25))
        let seamW: CGFloat = 1.5
        let sideW = max(10, (w - centerW - seamW * 2) * 0.5)

        leftPane.frame = CGRect(x: 0, y: 0, width: sideW, height: h)
        leftSeam.frame = CGRect(x: sideW, y: 4, width: seamW, height: max(4, h - 8))
        centerPane.frame = CGRect(x: sideW + seamW, y: 0, width: centerW, height: h)
        rightSeam.frame = CGRect(x: sideW + seamW + centerW, y: 4, width: seamW, height: max(4, h - 8))
        rightPane.frame = CGRect(x: sideW + seamW * 2 + centerW, y: 0, width: w - (sideW + seamW * 2 + centerW), height: h)

        let pillInsetH: CGFloat = isTrackpadMode ? 4 : 6
        let pillInsetV: CGFloat = 5
        centerPill.frame = centerPane.bounds.insetBy(dx: pillInsetH, dy: pillInsetV)
    }

    public func updateState(
        leftPressed: Bool,
        rightPressed: Bool,
        isTrackpadMode: Bool,
        compact: Bool,
        theme: DeckTheme
    ) {
        let modeChanged = (self.isTrackpadMode != isTrackpadMode)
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

        let symName = isTrackpadMode ? "keyboard" : "rectangle.and.hand.point.up.left"
        let tint: UIColor = isTrackpadMode
            ? theme.keyFnAccent.uiColor
            : theme.topBarForeground.uiColor

        let symConfig = UIImage.SymbolConfiguration(pointSize: compact ? 11.5 : 13.0, weight: .semibold)
        centerIcon.image = UIImage(systemName: symName, withConfiguration: symConfig)
        centerIcon.tintColor = tint

        if isTrackpadMode {
            centerLabel.isHidden = true
            centerLabel.text = nil
        } else {
            centerLabel.isHidden = false
            centerLabel.text = L10n.t(zh: "触控", en: "Pad", ja: "パッド", ko: "패드")
            centerLabel.textColor = tint
        }

        if isCenterPressed {
            centerPill.backgroundColor = theme.topBarPillFill.uiColor.withAlphaComponent(0.24)
            centerPill.layer.borderColor = theme.topBarDivider.uiColor.cgColor
        } else if isTrackpadMode {
            centerPill.backgroundColor = theme.keyFnAccent.uiColor.withAlphaComponent(0.18)
            centerPill.layer.borderColor = theme.keyFnAccent.uiColor.withAlphaComponent(0.48).cgColor
        } else {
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

// MARK: - Sculpted Textless Realistic Laptop Mouse Key View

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

    var idleTopColor = UIColor(red: 0.140, green: 0.148, blue: 0.172, alpha: 1.0)
    var idleBottomColor = UIColor(red: 0.108, green: 0.114, blue: 0.134, alpha: 1.0)
    var pressedTopColor = UIColor(red: 0.088, green: 0.095, blue: 0.115, alpha: 1.0)
    var pressedBottomColor = UIColor(red: 0.132, green: 0.144, blue: 0.175, alpha: 1.0)
    var bevelHighlightColor = UIColor.white.withAlphaComponent(0.14)
    var accentStripColor = UIColor.white.withAlphaComponent(0.16)
    private var appliedThemeID: DeckThemeID?

    func applyTheme(_ theme: DeckTheme) {
        guard appliedThemeID != theme.id else { return }
        appliedThemeID = theme.id
        idleTopColor = theme.mouseKeyIdleTop.uiColor
        idleBottomColor = theme.mouseKeyIdleBottom.uiColor
        pressedTopColor = theme.mouseKeyPressedTop.uiColor
        pressedBottomColor = theme.mouseKeyPressedBottom.uiColor
        bevelHighlightColor = theme.mouseKeyBevelHighlight.uiColor
        accentStripColor = theme.mouseKeyAccentStrip.uiColor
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

        let inset = bounds.insetBy(dx: 1.5, dy: 2.0)
        let path = UIBezierPath(roundedRect: inset, cornerRadius: 8.0)

        ctx.saveGState()
        ctx.addPath(path.cgPath)
        ctx.clip()

        let colors = [
            (isPressed ? pressedTopColor : idleTopColor).cgColor,
            (isPressed ? pressedBottomColor : idleBottomColor).cgColor
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: inset.midX, y: inset.minY),
                end: CGPoint(x: inset.midX, y: inset.maxY),
                options: []
            )
        }

        // Top sculpted bevel highlight when idle; subtle recessed top shadow when pressed
        if isPressed {
            UIColor.black.withAlphaComponent(0.32).setFill()
            ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: inset.width, height: 2.0))
        } else {
            bevelHighlightColor.setFill()
            ctx.fill(CGRect(x: inset.minX, y: inset.minY, width: inset.width, height: 1.0))
        }

        // Subtle tactile hardware ridge (textless laptop physical button signature)
        let ridgeW = min(28, inset.width * 0.24)
        let ridgeH: CGFloat = 2.0
        let ridgeX = (side == .left)
            ? inset.maxX - ridgeW - 14
            : inset.minX + 14
        let ridgeRect = CGRect(
            x: ridgeX,
            y: inset.minY + (isPressed ? 6.5 : 5.5),
            width: ridgeW,
            height: ridgeH
        )
        accentStripColor.setFill()
        UIBezierPath(roundedRect: ridgeRect, cornerRadius: 1.0).fill()

        ctx.restoreGState()

        // Crisp subtle perimeter bevel
        UIColor.white.withAlphaComponent(isPressed ? 0.04 : 0.08).setStroke()
        path.lineWidth = 0.6
        path.stroke()
    }
}
