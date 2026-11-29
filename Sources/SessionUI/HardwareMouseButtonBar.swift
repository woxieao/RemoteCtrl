import SwiftUI
import UIKit

/// ThinkPad-style 3-segment hardware deck bar supporting true independent multi-touch:
/// Left physical button (L) | Center one-tap [Trackpad / Keyboard] thumb toggle | Right physical button (R).
/// Users can hold L/R with one thumb while dragging across the upper surface with another finger,
/// or tap the center key anytime to flip cleanly between 100% keyboard and 100% pure laptop trackpad.
public struct HardwareMouseButtonBar: UIViewRepresentable {
    public let pointer: PointerController
    public let isTrackpadMode: Bool
    public var compact: Bool = false
    public let onToggleTrackpad: () -> Void

    public init(
        pointer: PointerController,
        isTrackpadMode: Bool,
        compact: Bool = false,
        onToggleTrackpad: @escaping () -> Void
    ) {
        self.pointer = pointer
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.onToggleTrackpad = onToggleTrackpad
    }

    public func makeUIView(context: Context) -> MouseButtonPairView {
        MouseButtonPairView(
            pointer: pointer,
            isTrackpadMode: isTrackpadMode,
            compact: compact,
            onToggleTrackpad: onToggleTrackpad
        )
    }

    public func updateUIView(_ uiView: MouseButtonPairView, context: Context) {
        uiView.onToggleTrackpad = onToggleTrackpad
        uiView.updateState(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld,
            isTrackpadMode: isTrackpadMode,
            compact: compact
        )
    }
}

@MainActor
public final class MouseButtonPairView: UIView {
    private enum SegmentTouch {
        case mouse(MouseButton)
        case centerToggle
    }

    private let pointer: PointerController
    public var onToggleTrackpad: () -> Void

    private let leftPane = UIView()
    private let centerPane = UIView()
    private let centerPill = UIView()
    private let rightPane = UIView()
    private let leftDivider = UIView()
    private let rightDivider = UIView()

    private let leftMark = UILabel()
    private let rightMark = UILabel()
    private let centerIcon = UIImageView()
    private let centerLabel = UILabel()
    private let centerStack = UIStackView()

    private var activeTouches: [ObjectIdentifier: SegmentTouch] = [:]
    private var isTrackpadMode: Bool
    private var compact: Bool
    private var isCenterPressed: Bool = false

    private let idleColor = UIColor(red: 0.115, green: 0.122, blue: 0.143, alpha: 1.0)
    private let pressedColor = UIColor(red: 0.215, green: 0.235, blue: 0.290, alpha: 1.0)
    private let centerIdlePill = UIColor.white.withAlphaComponent(0.07)
    private let centerPressedPill = UIColor.white.withAlphaComponent(0.18)
    private let centerActivePill = UIColor.systemCyan.withAlphaComponent(0.20)
    private let centerActiveBorder = UIColor.systemCyan.withAlphaComponent(0.45)

    public init(
        pointer: PointerController,
        isTrackpadMode: Bool,
        compact: Bool,
        onToggleTrackpad: @escaping () -> Void
    ) {
        self.pointer = pointer
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        self.onToggleTrackpad = onToggleTrackpad
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        backgroundColor = idleColor

        leftPane.backgroundColor = idleColor
        centerPane.backgroundColor = idleColor
        rightPane.backgroundColor = idleColor
        leftDivider.backgroundColor = UIColor.white.withAlphaComponent(0.10)
        rightDivider.backgroundColor = UIColor.white.withAlphaComponent(0.10)

        centerPill.layer.cornerRadius = compact ? 7 : 9
        centerPill.layer.cornerCurve = .continuous
        centerPill.layer.borderWidth = 0.8

        leftMark.text = compact ? "L" : "左键"
        rightMark.text = compact ? "R" : "右键"
        for label in [leftMark, rightMark] {
            label.font = .systemFont(ofSize: compact ? 11.5 : 12.5, weight: .medium)
            label.textColor = UIColor.white.withAlphaComponent(0.42)
            label.isUserInteractionEnabled = false
            label.translatesAutoresizingMaskIntoConstraints = false
        }

        centerIcon.contentMode = .scaleAspectFit
        centerIcon.isUserInteractionEnabled = false
        centerLabel.font = .systemFont(ofSize: compact ? 11.5 : 12.5, weight: .semibold)
        centerLabel.isUserInteractionEnabled = false

        centerStack.axis = .horizontal
        centerStack.alignment = .center
        centerStack.spacing = compact ? 4 : 5
        centerStack.isUserInteractionEnabled = false
        centerStack.translatesAutoresizingMaskIntoConstraints = false
        centerStack.addArrangedSubview(centerIcon)
        centerStack.addArrangedSubview(centerLabel)

        for sub in [leftPane, centerPane, rightPane, leftDivider, rightDivider] {
            sub.isUserInteractionEnabled = false
            sub.translatesAutoresizingMaskIntoConstraints = false
            addSubview(sub)
        }
        centerPill.isUserInteractionEnabled = false
        centerPill.translatesAutoresizingMaskIntoConstraints = false

        leftPane.addSubview(leftMark)
        rightPane.addSubview(rightMark)
        centerPane.addSubview(centerPill)
        centerPill.addSubview(centerStack)

        NSLayoutConstraint.activate([
            leftPane.leadingAnchor.constraint(equalTo: leadingAnchor),
            leftPane.topAnchor.constraint(equalTo: topAnchor),
            leftPane.bottomAnchor.constraint(equalTo: bottomAnchor),
            leftPane.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.34),

            centerPane.leadingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            centerPane.topAnchor.constraint(equalTo: topAnchor),
            centerPane.bottomAnchor.constraint(equalTo: bottomAnchor),
            centerPane.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.32),

            rightPane.leadingAnchor.constraint(equalTo: centerPane.trailingAnchor),
            rightPane.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightPane.topAnchor.constraint(equalTo: topAnchor),
            rightPane.bottomAnchor.constraint(equalTo: bottomAnchor),

            leftDivider.leadingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            leftDivider.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            leftDivider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            leftDivider.widthAnchor.constraint(equalToConstant: 1),

            rightDivider.leadingAnchor.constraint(equalTo: centerPane.trailingAnchor),
            rightDivider.topAnchor.constraint(equalTo: topAnchor, constant: 9),
            rightDivider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
            rightDivider.widthAnchor.constraint(equalToConstant: 1),

            leftMark.centerXAnchor.constraint(equalTo: leftPane.centerXAnchor),
            leftMark.centerYAnchor.constraint(equalTo: leftPane.centerYAnchor),

            rightMark.centerXAnchor.constraint(equalTo: rightPane.centerXAnchor),
            rightMark.centerYAnchor.constraint(equalTo: rightPane.centerYAnchor),

            centerPill.leadingAnchor.constraint(equalTo: centerPane.leadingAnchor, constant: 6),
            centerPill.trailingAnchor.constraint(equalTo: centerPane.trailingAnchor, constant: -6),
            centerPill.topAnchor.constraint(equalTo: centerPane.topAnchor, constant: 5),
            centerPill.bottomAnchor.constraint(equalTo: centerPane.bottomAnchor, constant: -5),

            centerStack.centerXAnchor.constraint(equalTo: centerPill.centerXAnchor),
            centerStack.centerYAnchor.constraint(equalTo: centerPill.centerYAnchor)
        ])

        refreshVisuals(leftPressed: false, rightPressed: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func updateState(
        leftPressed: Bool,
        rightPressed: Bool,
        isTrackpadMode: Bool,
        compact: Bool
    ) {
        self.isTrackpadMode = isTrackpadMode
        self.compact = compact
        leftMark.text = compact ? "L" : "左键"
        rightMark.text = compact ? "R" : "右键"
        refreshVisuals(leftPressed: leftPressed, rightPressed: rightPressed)
    }

    private func refreshVisuals(leftPressed: Bool, rightPressed: Bool) {
        leftPane.backgroundColor = leftPressed ? pressedColor : idleColor
        rightPane.backgroundColor = rightPressed ? pressedColor : idleColor

        let symName = isTrackpadMode ? "keyboard" : "rectangle.and.hand.point.up.left"
        let title = isTrackpadMode ? "键盘" : (compact ? "触控" : "触控板")
        let tint: UIColor = isTrackpadMode
            ? UIColor.systemCyan
            : UIColor.white.withAlphaComponent(0.84)

        let symConfig = UIImage.SymbolConfiguration(pointSize: compact ? 11.5 : 13.0, weight: .semibold)
        centerIcon.image = UIImage(systemName: symName, withConfiguration: symConfig)
        centerIcon.tintColor = tint
        centerLabel.text = title
        centerLabel.textColor = tint

        if isCenterPressed {
            centerPill.backgroundColor = centerPressedPill
            centerPill.layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        } else if isTrackpadMode {
            centerPill.backgroundColor = centerActivePill
            centerPill.layer.borderColor = centerActiveBorder.cgColor
        } else {
            centerPill.backgroundColor = centerIdlePill
            centerPill.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        }
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let w = max(bounds.width, 1)
        for touch in touches {
            let loc = touch.location(in: self)
            let id = ObjectIdentifier(touch)
            if loc.x < w * 0.34 {
                activeTouches[id] = .mouse(.left)
                pointer.pressPhysicalButton(.left)
            } else if loc.x > w * 0.66 {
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
