import CoreGraphics
import Foundation
import Observation

/// Single source of truth for remote pointer position, button hold states, drag-lock,
/// and active viewport interaction strategy. Shared by both the viewport and lower hardware trackpad.
@MainActor
@Observable
public final class PointerController {
    private static let fullscreenModeStorageKey = "decktop.pointer.fullscreenMode"

    public private(set) var mode: PointerInputMode
    /// When the lower keyboard/trackpad deck is open, the upper viewport automatically acts as a direct touchscreen.
    public private(set) var isConsoleDocked: Bool = false
    public private(set) var remotePosition: CGPoint = CGPoint(x: 960, y: 600)
    public private(set) var isLeftButtonHeld: Bool = false
    public private(set) var isRightButtonHeld: Bool = false
    public private(set) var dragLockEnabled: Bool = false

    public var desktopSize: CGSize = CGSize(width: 1920, height: 1200)

    public var effectiveViewportMode: PointerInputMode {
        isConsoleDocked ? .directTouch : mode
    }

    private weak var engine: (any GraphicalDesktopEngine)?
    private var activeBehavior: any PointerBehavior
    private var effectiveViewportBehavior: any PointerBehavior {
        isConsoleDocked ? DirectTouchPointerBehavior() : activeBehavior
    }
    private var tapHoldDragActive: Bool = false
    private var scrollResidualX: CGFloat = 0
    private var scrollResidualY: CGFloat = 0

    public init() {
        let initialMode: PointerInputMode
        if let saved = UserDefaults.standard.string(forKey: Self.fullscreenModeStorageKey),
           let parsed = PointerInputMode(rawValue: saved) {
            initialMode = parsed
        } else {
            initialMode = .trackpadCursor
        }
        self.mode = initialMode
        self.activeBehavior = switch initialMode {
        case .trackpadCursor: TrackpadPointerBehavior()
        case .directTouch: DirectTouchPointerBehavior()
        }
    }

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
        UserDefaults.standard.set(nextMode.rawValue, forKey: Self.fullscreenModeStorageKey)
        activeBehavior = switch nextMode {
        case .trackpadCursor: TrackpadPointerBehavior()
        case .directTouch: DirectTouchPointerBehavior()
        }
        HapticFeedback.modeSwitch()
    }

    public func toggleMode() {
        setMode(mode == .trackpadCursor ? .directTouch : .trackpadCursor)
    }

    public func setConsoleDocked(_ docked: Bool) {
        guard isConsoleDocked != docked else { return }
        releaseAllButtons()
        isConsoleDocked = docked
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

    // MARK: - Viewport Gesture Routing (Delegated to Effective Strategy)

    public func handleViewportTap(at remotePoint: CGPoint) {
        effectiveViewportBehavior.handleViewportTap(at: remotePoint, controller: self)
    }

    public func handleViewportTwoFingerTap(at remotePoint: CGPoint) {
        effectiveViewportBehavior.handleViewportTwoFingerTap(at: remotePoint, controller: self)
    }

    public func handleViewportSinglePanBegan(at remotePoint: CGPoint) {
        effectiveViewportBehavior.handleViewportSinglePanBegan(at: remotePoint, controller: self)
    }

    public func handleViewportSinglePanChanged(translation: CGPoint, velocity: CGPoint, absoluteRemote: CGPoint) {
        effectiveViewportBehavior.handleViewportSinglePanChanged(
            translation: translation,
            velocity: velocity,
            absoluteRemote: absoluteRemote,
            controller: self
        )
    }

    public func handleViewportSinglePanEnded() {
        effectiveViewportBehavior.handleViewportSinglePanEnded(controller: self)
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

    /// Moves cursor directly to an absolute remote pixel coordinate and sends a crisp left-click.
    public func directTap(at remotePoint: CGPoint) {
        moveCursorAbsolute(to: remotePoint)
        tapButton(.left)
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

    public func pressPhysicalButton(_ button: PointerButton) {
        pressButton(button, haptic: .mouseDown)
    }

    public func releasePhysicalButton(_ button: PointerButton) {
        releaseButton(button)
    }

    public func pressButton(_ button: PointerButton, haptic: ButtonHapticStyle) {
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

    public func releaseButton(_ button: PointerButton) {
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

    public func tapButton(_ button: PointerButton) {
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

        var inputs: [RemoteInput] = []
        if abs(scrollResidualY) >= 12.0 {
            let emit = Int(scrollResidualY.rounded(.towardZero))
            let clampedEmit = max(-180, min(180, emit))
            scrollResidualY -= CGFloat(emit)
            inputs.append(.scroll(delta: Int16(clamping: clampedEmit), horizontal: false, x: x, y: y))
        }
        if abs(scrollResidualX) >= 12.0 {
            let emit = Int(scrollResidualX.rounded(.towardZero))
            let clampedEmit = max(-180, min(180, emit))
            scrollResidualX -= CGFloat(emit)
            inputs.append(.scroll(delta: Int16(clamping: clampedEmit), horizontal: true, x: x, y: y))
        }
        if !inputs.isEmpty {
            engine.send(inputs)
        }
    }

    // MARK: - Wire Helpers

    private func sendMove(to point: CGPoint) {
        guard let engine else { return }
        engine.send([.pointerMove(
            x: UInt16(clamping: Int(point.x)),
            y: UInt16(clamping: Int(point.y))
        )])
    }

    private func sendButton(_ button: PointerButton, isDown: Bool) {
        guard let engine else { return }
        engine.send([.pointerButton(
            button,
            down: isDown,
            x: UInt16(clamping: Int(remotePosition.x)),
            y: UInt16(clamping: Int(remotePosition.y))
        )])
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
