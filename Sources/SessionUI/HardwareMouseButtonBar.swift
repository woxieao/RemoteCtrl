import SwiftUI
import UIKit

/// Physical-style Left / Right mouse button strip supporting true independent multi-touch.
/// Remains stationary beneath the unified keyboard/trackpad surface so users can tap L/R at any time
/// or hold L with one thumb while dragging across the upper trackpad surface with another finger.
public struct HardwareMouseButtonBar: UIViewRepresentable {
    public let pointer: PointerController
    public var compact: Bool = false

    public init(pointer: PointerController, compact: Bool = false) {
        self.pointer = pointer
        self.compact = compact
    }

    public func makeUIView(context: Context) -> MouseButtonPairView {
        MouseButtonPairView(pointer: pointer, compact: compact)
    }

    public func updateUIView(_ uiView: MouseButtonPairView, context: Context) {
        uiView.updateHighlight(
            leftPressed: pointer.isLeftButtonHeld,
            rightPressed: pointer.isRightButtonHeld
        )
    }
}

@MainActor
public final class MouseButtonPairView: UIView {
    private let pointer: PointerController
    private let leftPane = UIView()
    private let rightPane = UIView()
    private let divider = UIView()
    private let leftMark = UILabel()
    private let rightMark = UILabel()

    private var activeTouches: [ObjectIdentifier: MouseButton] = [:]

    private let idleColor = UIColor(red: 0.120, green: 0.127, blue: 0.148, alpha: 1.0)
    private let pressedColor = UIColor(red: 0.215, green: 0.235, blue: 0.290, alpha: 1.0)

    public init(pointer: PointerController, compact: Bool) {
        self.pointer = pointer
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        backgroundColor = idleColor

        leftPane.backgroundColor = idleColor
        rightPane.backgroundColor = idleColor
        divider.backgroundColor = UIColor.white.withAlphaComponent(0.11)

        leftMark.text = compact ? "L" : "左键"
        rightMark.text = compact ? "R" : "右键"
        for label in [leftMark, rightMark] {
            label.font = .systemFont(ofSize: compact ? 11.5 : 12.5, weight: .medium)
            label.textColor = UIColor.white.withAlphaComponent(0.36)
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

    public func updateHighlight(leftPressed: Bool, rightPressed: Bool) {
        leftPane.backgroundColor = leftPressed ? pressedColor : idleColor
        rightPane.backgroundColor = rightPressed ? pressedColor : idleColor
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let loc = touch.location(in: self)
            let button: MouseButton = loc.x <= bounds.width * 0.5 ? .left : .right
            activeTouches[ObjectIdentifier(touch)] = button
            pointer.pressPhysicalButton(button)
        }
        syncHighlight()
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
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
