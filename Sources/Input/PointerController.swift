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

    private weak var engine: (any GraphicalDesktopEngine)?
    private var activeBehavior: any PointerBehavior = TrackpadPointerBehavior()
    private var tapHoldDragActive: Bool = false
    private var scrollResidualX: CGFloat = 0
    private var scrollResidualY: CGFloat = 0
    private var pinchResidual: CGFloat = 0

    public init() {}

    public func attach(engine: (any GraphicalDesktopEngine)?) {
        releaseAllButtons()
        self.engine = engine
    }

    public func syncRemotePositionFromServer(_ point: CGPoint) {
        remotePosition = clamped(point)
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

    // MARK: - Precision Trackpad & Hardware Mouse Buttons

    public func moveCursorByTrackpad(translation: CGPoint, velocity: CGPoint, sensitivity: CGFloat = 1.0) {
        let speed = hypot(velocity.x, velocity.y)
        let accel = min(3.4, max(1.05, 1.05 + (speed / 680.0) * 1.55)) * sensitivity
        let next = clamped(CGPoint(
            x: remotePosition.x + translation.x * accel,
            y: remotePosition.y + translation.y * accel
        ))
        remotePosition = next
        sendMove(to: next)
    }

    public func moveCursorAbsolute(to remotePoint: CGPoint) {
        let next = clamped(remotePoint)
        remotePosition = next
        sendMove(to: next)
    }

    public func beginTrackpadPan() {
        if dragLockEnabled && !isLeftButtonHeld {
            pressButton(.left, haptic: .dragGrab)
        }
    }

    public func endTrackpadPan() {
        if dragLockEnabled && isLeftButtonHeld {
            releaseButton(.left)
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
        releaseButton(.left)
    }

    public func pressPhysicalButton(_ button: MouseButton) {
        pressButton(button, haptic: .mouseDown)
    }

    public func releasePhysicalButton(_ button: MouseButton) {
        releaseButton(button)
    }

    public func pressButton(_ button: MouseButton, haptic: ButtonHapticStyle) {
        switch button {
        case .left:
            guard !isLeftButtonHeld else { return }
            isLeftButtonHeld = true
        case .right:
            guard !isRightButtonHeld else { return }
            isRightButtonHeld = true
        case .middle:
            break
        }
        sendButton(button, isDown: true)
        switch haptic {
        case .mouseDown: HapticFeedback.mouseDown()
        case .dragGrab: HapticFeedback.dragGrab()
        case .none: break
        }
    }

    public func releaseButton(_ button: MouseButton) {
        switch button {
        case .left:
            guard isLeftButtonHeld else { return }
            isLeftButtonHeld = false
            sendButton(.left, isDown: false)
            HapticFeedback.mouseUp()
        case .right:
            guard isRightButtonHeld else { return }
            isRightButtonHeld = false
            sendButton(.right, isDown: false)
            HapticFeedback.mouseUp()
        case .middle:
            sendButton(.middle, isDown: false)
        }
    }

    public func tapButton(_ button: MouseButton) {
        switch button {
        case .left:
            HapticFeedback.leftClick()
            sendButton(.left, isDown: true)
            sendButton(.left, isDown: false)
        case .right:
            HapticFeedback.rightClick()
            sendButton(.right, isDown: true)
            sendButton(.right, isDown: false)
        case .middle:
            HapticFeedback.keyTap()
            sendButton(.middle, isDown: true)
            sendButton(.middle, isDown: false)
        }
    }

    public func resetScrollAccumulator() {
        scrollResidualX = 0
        scrollResidualY = 0
    }

    public func resetPinchAccumulator() {
        pinchResidual = 0
    }

    /// Sends wheel ticks paired with a held Ctrl modifier for laptop-style two-finger pinch zoom.
    /// Positive `spanDelta` (fingers spreading apart) zooms IN (positive wheel).
    public func sendPinchZoom(spanDelta: CGFloat) {
        guard let engine else { return }
        pinchResidual += spanDelta * 2.8
        let stepThreshold: CGFloat = 34.0
        guard abs(pinchResidual) >= stepThreshold else { return }

        let x = UInt16(clamping: Int(remotePosition.x))
        let y = UInt16(clamping: Int(remotePosition.y))
        while abs(pinchResidual) >= stepThreshold {
            let zoomIn = pinchResidual > 0
            pinchResidual -= zoomIn ? stepThreshold : -stepThreshold
            engine.sendScroll(delta: zoomIn ? 120 : -120, horizontal: false, x: x, y: y)
        }
    }

    public func scroll(delta: CGPoint) {
        guard let engine else { return }

        // Soft dominant-axis lock: keeps vertical scrolling crisp without accidental horizontal jitter
        var dx = delta.x
        var dy = delta.y
        if abs(dy) > abs(dx) * 2.2 {
            dx = 0
        } else if abs(dx) > abs(dy) * 2.2 {
            dy = 0
        }

        // Natural laptop trackpad scrolling:
        // - Swipe fingers UP (dy < 0) -> RDP negative wheel -> content scrolls UP (revealing lower content)
        // - Swipe fingers RIGHT (dx > 0) -> RDP negative hWheel -> content scrolls RIGHT (revealing left content)
        scrollResidualY += dy * 4.5
        scrollResidualX += -dx * 4.5

        let x = UInt16(clamping: Int(remotePosition.x))
        let y = UInt16(clamping: Int(remotePosition.y))

        if abs(scrollResidualY) >= 12.0 {
            let emit = Int(scrollResidualY.rounded(.towardZero))
            let clampedEmit = max(-180, min(180, emit))
            scrollResidualY -= CGFloat(emit)
            engine.sendScroll(delta: Int16(clamping: clampedEmit), horizontal: false, x: x, y: y)
        }
        if abs(scrollResidualX) >= 12.0 {
            let emit = Int(scrollResidualX.rounded(.towardZero))
            let clampedEmit = max(-180, min(180, emit))
            scrollResidualX -= CGFloat(emit)
            engine.sendScroll(delta: Int16(clamping: clampedEmit), horizontal: true, x: x, y: y)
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
