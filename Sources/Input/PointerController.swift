import CoreGraphics
import Foundation
import Observation

/// Single source of truth for remote pointer position, button hold states, drag-lock,
/// and active viewport interaction strategy. Shared by both the viewport and lower hardware trackpad.
@MainActor
@Observable
public final class PointerController {
    public private(set) var mode: PointerInputMode = .trackpadCursor
    public private(set) var remotePosition: CGPoint = CGPoint(x: 960, y: 600)
    public private(set) var isLeftButtonHeld: Bool = false
    public private(set) var isRightButtonHeld: Bool = false
    public private(set) var dragLockEnabled: Bool = false

    public var desktopSize: CGSize = CGSize(width: 1920, height: 1200)

    /// Invoked whenever a clean short left-click occurs (used by InputDeckController for auto-keyboard).
    public var onShortLeftClick: (@MainActor (CGPoint) -> Void)?
    /// Invoked whenever remote cursor coordinate updates (keeps renderer & focus tracker in sync).
    public var onPositionUpdated: (@MainActor (CGPoint) -> Void)?

    private weak var engine: (any GraphicalDesktopEngine)?
    private var activeBehavior: any PointerBehavior = TrackpadPointerBehavior()
    private var leftPressOrigin: CGPoint = .zero
    private var tapHoldDragActive: Bool = false

    public init() {}

    public func attach(engine: (any GraphicalDesktopEngine)?) {
        releaseAllButtons()
        self.engine = engine
    }

    public func syncRemotePositionFromServer(_ point: CGPoint) {
        remotePosition = clamped(point)
        onPositionUpdated?(remotePosition)
    }

    public func setMode(_ nextMode: PointerInputMode) {
        guard mode != nextMode else { return }
        releaseAllButtons()
        mode = nextMode
        activeBehavior = switch nextMode {
        case .trackpadCursor: TrackpadPointerBehavior()
        case .directTouch: DirectTouchPointerBehavior()
        }
        HapticFeedback.modeSwitch()
    }

    public func toggleMode() {
        setMode(mode == .trackpadCursor ? .directTouch : .trackpadCursor)
    }

    public func toggleDragLock() {
        if dragLockEnabled {
            dragLockEnabled = false
            releaseAllButtons()
            HapticFeedback.mouseUp()
        } else {
            dragLockEnabled = true
            HapticFeedback.dragGrab()
        }
    }

    public func releaseAllButtons() {
        if isLeftButtonHeld {
            sendButton(.left, isDown: false)
            isLeftButtonHeld = false
        }
        if isRightButtonHeld {
            sendButton(.right, isDown: false)
            isRightButtonHeld = false
        }
        tapHoldDragActive = false
    }

    // MARK: - Viewport Gesture Routing (Delegated to Active Strategy)

    public func handleViewportTap(at remotePoint: CGPoint) {
        activeBehavior.handleViewportTap(at: remotePoint, controller: self)
    }

    public func handleViewportTwoFingerTap(at remotePoint: CGPoint) {
        activeBehavior.handleViewportTwoFingerTap(at: remotePoint, controller: self)
    }

    public func handleViewportSinglePanBegan(at remotePoint: CGPoint) {
        activeBehavior.handleViewportSinglePanBegan(at: remotePoint, controller: self)
    }

    public func handleViewportSinglePanChanged(translation: CGPoint, velocity: CGPoint, absoluteRemote: CGPoint) {
        activeBehavior.handleViewportSinglePanChanged(
            translation: translation,
            velocity: velocity,
            absoluteRemote: absoluteRemote,
            controller: self
        )
    }

    public func handleViewportSinglePanEnded() {
        activeBehavior.handleViewportSinglePanEnded(controller: self)
    }

    public func handleViewportLongPressBegan(at remotePoint: CGPoint) {
        activeBehavior.handleViewportLongPressBegan(at: remotePoint, controller: self)
    }

    // MARK: - Precision Trackpad & Hardware Mouse Buttons

    public func moveCursorByTrackpad(translation: CGPoint, velocity: CGPoint, sensitivity: CGFloat = 1.0) {
        let speed = hypot(velocity.x, velocity.y)
        let accel = min(3.4, max(1.05, 1.05 + (speed / 680.0) * 1.55)) * sensitivity
        let next = clamped(CGPoint(
            x: remotePosition.x + translation.x * accel,
            y: remotePosition.y + translation.y * accel
        ))
        remotePosition = next
        onPositionUpdated?(next)
        sendMove(to: next)
    }

    public func moveCursorAbsolute(to remotePoint: CGPoint) {
        let next = clamped(remotePoint)
        remotePosition = next
        onPositionUpdated?(next)
        sendMove(to: next)
    }

    public func beginTrackpadPan() {
        if dragLockEnabled && !isLeftButtonHeld {
            pressButton(.left, haptic: .dragGrab)
        }
    }

    public func endTrackpadPan() {
        if dragLockEnabled && isLeftButtonHeld {
            releaseButton(.left, emitShortClickIfStationary: false)
        }
    }

    /// MacBook-style double-tap-and-hold drag (tap, then hold & slide).
    public func beginTapHoldDrag() {
        tapHoldDragActive = true
        if !isLeftButtonHeld {
            pressButton(.left, haptic: .dragGrab)
        }
    }

    public func endTapHoldDrag() {
        guard tapHoldDragActive else { return }
        tapHoldDragActive = false
        releaseButton(.left, emitShortClickIfStationary: false)
    }

    public func pressPhysicalButton(_ button: MouseButton) {
        pressButton(button, haptic: .mouseDown)
    }

    public func releasePhysicalButton(_ button: MouseButton) {
        releaseButton(button, emitShortClickIfStationary: button == .left)
    }

    public func pressButton(_ button: MouseButton, haptic: ButtonHapticStyle) {
        switch button {
        case .left:
            guard !isLeftButtonHeld else { return }
            isLeftButtonHeld = true
            leftPressOrigin = remotePosition
        case .right:
            guard !isRightButtonHeld else { return }
            isRightButtonHeld = true
        }
        sendButton(button, isDown: true)
        switch haptic {
        case .mouseDown: HapticFeedback.mouseDown()
        case .dragGrab: HapticFeedback.dragGrab()
        case .none: break
        }
    }

    public func releaseButton(_ button: MouseButton, emitShortClickIfStationary: Bool) {
        switch button {
        case .left:
            guard isLeftButtonHeld else { return }
            isLeftButtonHeld = false
            sendButton(.left, isDown: false)
            HapticFeedback.mouseUp()
            if emitShortClickIfStationary {
                let travel = hypot(remotePosition.x - leftPressOrigin.x, remotePosition.y - leftPressOrigin.y)
                if travel <= 12 {
                    onShortLeftClick?(remotePosition)
                }
            }
        case .right:
            guard isRightButtonHeld else { return }
            isRightButtonHeld = false
            sendButton(.right, isDown: false)
            HapticFeedback.mouseUp()
        }
    }

    public func tapButton(_ button: MouseButton) {
        switch button {
        case .left:
            HapticFeedback.leftClick()
            sendButton(.left, isDown: true)
            sendButton(.left, isDown: false)
            onShortLeftClick?(remotePosition)
        case .right:
            HapticFeedback.rightClick()
            sendButton(.right, isDown: true)
            sendButton(.right, isDown: false)
        }
    }

    public func scroll(delta: CGPoint) {
        guard let engine else { return }
        let x = UInt16(clamping: Int(remotePosition.x))
        let y = UInt16(clamping: Int(remotePosition.y))
        if abs(delta.y) >= 1.5 {
            engine.sendScroll(delta: Int16(clamping: Int(delta.y * 3.0)), horizontal: false, x: x, y: y)
        }
        if abs(delta.x) >= 1.5 {
            engine.sendScroll(delta: Int16(clamping: Int(delta.x * 3.0)), horizontal: true, x: x, y: y)
        }
    }

    // MARK: - Wire Helpers

    private func sendMove(to point: CGPoint) {
        guard let engine else { return }
        engine.sendMouse(
            flags: RemotePointerFlags.move.rawValue,
            x: UInt16(clamping: Int(point.x)),
            y: UInt16(clamping: Int(point.y))
        )
    }

    private func sendButton(_ button: MouseButton, isDown: Bool) {
        guard let engine else { return }
        var flags = button.pointerFlag
        if isDown { flags.insert(.down) }
        engine.sendMouse(
            flags: flags.rawValue,
            x: UInt16(clamping: Int(remotePosition.x)),
            y: UInt16(clamping: Int(remotePosition.y))
        )
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        let maxW = max(1, desktopSize.width - 1)
        let maxH = max(1, desktopSize.height - 1)
        return CGPoint(
            x: max(0, min(maxW, point.x)),
            y: max(0, min(maxH, point.y))
        )
    }
}

public enum ButtonHapticStyle: Sendable {
    case mouseDown
    case dragGrab
    case none
}
