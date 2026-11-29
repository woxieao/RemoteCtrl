import SwiftUI
import UIKit

/// Hardware-inspired matte precision trackpad paired with tactile physical-style Left / Right mouse buttons.
/// Uses UIKit multi-touch surfaces so users can hold the Left button with one thumb while dragging on the trackpad with another finger.
public struct HardwareTrackpadSurface: View {
    public let pointer: PointerController
    public var compact: Bool = false

    public init(pointer: PointerController, compact: Bool = false) {
        self.pointer = pointer
        self.compact = compact
    }

    public var body: some View {
        VStack(spacing: compact ? 4 : 6) {
            TrackpadTouchArea(pointer: pointer, compact: compact)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 12 : 16, style: .continuous)
                        .strokeBorder(
                            pointer.dragLockEnabled ? Color.accentColor.opacity(0.65) : Color.white.opacity(0.08),
                            lineWidth: pointer.dragLockEnabled ? 1.5 : 1
                        )
                )

            HardwareMouseButtonBar(pointer: pointer, compact: compact)
                .frame(height: compact ? 38 : 52)
                .clipShape(RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: compact ? 10 : 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                )
        }
    }
}

// MARK: - Precision Trackpad Touch Surface

private struct TrackpadTouchArea: UIViewRepresentable {
    let pointer: PointerController
    let compact: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(pointer: pointer, sensitivity: compact ? 1.35 : 1.05)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = UIColor(red: 0.09, green: 0.095, blue: 0.11, alpha: 1.0)
        view.isMultipleTouchEnabled = true

        // Subtle center tactile reference mark (less is more: no text walls)
        let dot = UIView()
        dot.backgroundColor = UIColor.white.withAlphaComponent(0.09)
        dot.layer.cornerRadius = 2.5
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.isUserInteractionEnabled = false
        view.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            dot.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 5),
            dot.heightAnchor.constraint(equalToConstant: 5)
        ])

        let oneFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleMove(_:)))
        oneFingerPan.minimumNumberOfTouches = 1
        oneFingerPan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(oneFingerPan)

        let twoFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScroll(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        view.addGestureRecognizer(twoFingerPan)

        let leftTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLeftTap))
        leftTap.numberOfTouchesRequired = 1
        view.addGestureRecognizer(leftTap)

        let rightTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleRightTap))
        rightTap.numberOfTouchesRequired = 2
        view.addGestureRecognizer(rightTap)

        // MacBook-style double-tap-and-hold drag
        let tapHoldDrag = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTapHoldDrag(_:)))
        tapHoldDrag.numberOfTapsRequired = 1
        tapHoldDrag.minimumPressDuration = 0.08
        tapHoldDrag.allowableMovement = 32
        view.addGestureRecognizer(tapHoldDrag)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.sensitivity = compact ? 1.35 : 1.05
    }

    @MainActor
    final class Coordinator: NSObject {
        let pointer: PointerController
        var sensitivity: CGFloat
        private var lastTapHoldLocation: CGPoint = .zero

        init(pointer: PointerController, sensitivity: CGFloat) {
            self.pointer = pointer
            self.sensitivity = sensitivity
        }

        @objc func handleMove(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            switch gesture.state {
            case .began:
                pointer.beginTrackpadPan()
            case .changed:
                let trans = gesture.translation(in: view)
                let vel = gesture.velocity(in: view)
                gesture.setTranslation(.zero, in: view)
                pointer.moveCursorByTrackpad(translation: trans, velocity: vel, sensitivity: sensitivity)
            case .ended, .cancelled, .failed:
                pointer.endTrackpadPan()
            default:
                break
            }
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let trans = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            pointer.scroll(delta: trans)
        }

        @objc func handleLeftTap() {
            pointer.tapButton(.left)
        }

        @objc func handleRightTap() {
            pointer.tapButton(.right)
        }

        @objc func handleTapHoldDrag(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            switch gesture.state {
            case .began:
                lastTapHoldLocation = loc
                pointer.beginTapHoldDrag()
            case .changed:
                let delta = CGPoint(x: loc.x - lastTapHoldLocation.x, y: loc.y - lastTapHoldLocation.y)
                lastTapHoldLocation = loc
                pointer.moveCursorByTrackpad(translation: delta, velocity: .zero, sensitivity: sensitivity * 1.15)
            case .ended, .cancelled, .failed:
                pointer.endTapHoldDrag()
            default:
                break
            }
        }
    }
}

// MARK: - Physical-Style Left / Right Mouse Button Pair (True Multi-Touch Hold + Drag)

private struct HardwareMouseButtonBar: UIViewRepresentable {
    let pointer: PointerController
    let compact: Bool

    func makeUIView(context: Context) -> MouseButtonPairView {
        MouseButtonPairView(pointer: pointer, compact: compact)
    }

    func updateUIView(_ uiView: MouseButtonPairView, context: Context) {
        uiView.updateHighlight(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld
        )
    }
}

@MainActor
private final class MouseButtonPairView: UIView {
    private let pointer: PointerController
    private let leftPane = UIView()
    private let rightPane = UIView()
    private let divider = UIView()
    private let leftMark = UILabel()
    private let rightMark = UILabel()

    private var activeTouches: [ObjectIdentifier: MouseButton] = [:]

    private let idleColor = UIColor(red: 0.125, green: 0.132, blue: 0.152, alpha: 1.0)
    private let pressedColor = UIColor(red: 0.21, green: 0.23, blue: 0.28, alpha: 1.0)

    init(pointer: PointerController, compact: Bool) {
        self.pointer = pointer
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = idleColor

        leftPane.backgroundColor = idleColor
        rightPane.backgroundColor = idleColor
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.10)

        leftMark.text = compact ? "L" : "左键"
        rightMark.text = compact ? "R" : "右键"
        for label in [leftMark, rightMark] {
            label.font = .systemFont(ofSize: compact ? 11 : 12, weight: .medium)
            label.textColor = UIColor.white.withAlphaComponent(0.32)
            label.isUserInteractionEnabled = false
            label.translatesAutoresizingMaskIntoConstraints = false
        }

        for sub in [leftPane, rightPane, divider] {
            sub.isUserInteractionEnabled = false
            sub.translatesAutoresizingMaskIntoConstraints = false
            addSubview(sub)
        }
        leftPane.addSubview(leftMark)
        rightPane.addSubview(rightMark)

        NSLayoutConstraint.activate([
            leftPane.leadingAnchor.constraint(equalTo: leadingAnchor),
            leftPane.topAnchor.constraint(equalTo: topAnchor),
            leftPane.bottomAnchor.constraint(equalTo: bottomAnchor),
            leftPane.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.5),

            rightPane.leadingAnchor.constraint(equalTo: leftPane.trailingAnchor),
            rightPane.trailingAnchor.constraint(equalTo: trailingAnchor),
            rightPane.topAnchor.constraint(equalTo: topAnchor),
            rightPane.bottomAnchor.constraint(equalTo: bottomAnchor),

            divider.centerXAnchor.constraint(equalTo: centerXAnchor),
            divider.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            divider.widthAnchor.constraint(equalToConstant: 1),

            leftMark.centerXAnchor.constraint(equalTo: leftPane.centerXAnchor),
            leftMark.centerYAnchor.constraint(equalTo: leftPane.centerYAnchor),
            rightMark.centerXAnchor.constraint(equalTo: rightPane.centerXAnchor),
            rightMark.centerYAnchor.constraint(equalTo: rightPane.centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func updateHighlight(leftPressed: Bool, rightPressed: Bool) {
        leftPane.backgroundColor = leftPressed ? pressedColor : idleColor
        rightPane.backgroundColor = rightPressed ? pressedColor : idleColor
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let loc = touch.location(in: self)
            let button: MouseButton = loc.x <= bounds.width * 0.5 ? .left : .right
            activeTouches[ObjectIdentifier(touch)] = button
            pointer.pressPhysicalButton(button)
        }
        syncHighlight()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    private func finish(_ touches: Set<UITouch>) {
        for touch in touches {
            if let button = activeTouches.removeValue(forKey: ObjectIdentifier(touch)) {
                pointer.releasePhysicalButton(button)
            }
        }
        syncHighlight()
    }

    private func syncHighlight() {
        updateHighlight(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld
        )
    }
}
