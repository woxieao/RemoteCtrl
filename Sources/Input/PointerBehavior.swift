import CoreGraphics
import Foundation

public enum PointerInputMode: String, CaseIterable, Identifiable, Sendable {
    case trackpadCursor = "触控板光标"
    case directTouch = "直接触控"

    public var id: String { rawValue }

    public var systemImage: String {
        switch self {
        case .trackpadCursor: "cursorarrow.motionlines"
        case .directTouch: "hand.point.up.left"
        }
    }
}

public enum MouseButton: Sendable {
    case left
    case right

    var pointerFlag: RemotePointerFlags {
        switch self {
        case .left: .button1
        case .right: .button2
        }
    }
}

/// Strategy contract encapsulating how viewport touch gestures translate into remote pointer actions.
@MainActor
public protocol PointerBehavior: Sendable {
    var mode: PointerInputMode { get }
    func handleViewportTap(at remotePoint: CGPoint, controller: PointerController)
    func handleViewportTwoFingerTap(at remotePoint: CGPoint, controller: PointerController)
    func handleViewportSinglePanBegan(at remotePoint: CGPoint, controller: PointerController)
    func handleViewportSinglePanChanged(
        translation: CGPoint,
        velocity: CGPoint,
        absoluteRemote: CGPoint,
        controller: PointerController
    )
    func handleViewportSinglePanEnded(controller: PointerController)
    func handleViewportLongPressBegan(at remotePoint: CGPoint, controller: PointerController)
}

/// Virtual trackpad cursor strategy (default): slide anywhere to glide remote cursor with acceleration;
/// tap anywhere to click at cursor without finger occlusion; drag-lock turns single pan into left-drag.
@MainActor
public struct TrackpadPointerBehavior: PointerBehavior {
    public let mode: PointerInputMode = .trackpadCursor
    public init() {}

    public func handleViewportTap(at remotePoint: CGPoint, controller: PointerController) {
        controller.tapButton(.left)
    }

    public func handleViewportTwoFingerTap(at remotePoint: CGPoint, controller: PointerController) {
        controller.tapButton(.right)
    }

    public func handleViewportSinglePanBegan(at remotePoint: CGPoint, controller: PointerController) {
        if controller.dragLockEnabled {
            controller.pressButton(.left, haptic: .dragGrab)
        }
    }

    public func handleViewportSinglePanChanged(
        translation: CGPoint,
        velocity: CGPoint,
        absoluteRemote: CGPoint,
        controller: PointerController
    ) {
        controller.moveCursorByTrackpad(translation: translation, velocity: velocity)
    }

    public func handleViewportSinglePanEnded(controller: PointerController) {
        if controller.dragLockEnabled && controller.isLeftButtonHeld {
            controller.releaseButton(.left, emitShortClickIfStationary: false)
        }
    }

    public func handleViewportLongPressBegan(at remotePoint: CGPoint, controller: PointerController) {
        controller.tapButton(.right)
    }
}

/// Direct touch strategy: tap hits exact touched coordinate; single pan drags directly when drag-lock is on
/// or glides/drags from the touched anchor.
@MainActor
public struct DirectTouchPointerBehavior: PointerBehavior {
    public let mode: PointerInputMode = .directTouch
    public init() {}

    public func handleViewportTap(at remotePoint: CGPoint, controller: PointerController) {
        controller.moveCursorAbsolute(to: remotePoint)
        controller.tapButton(.left)
    }

    public func handleViewportTwoFingerTap(at remotePoint: CGPoint, controller: PointerController) {
        controller.moveCursorAbsolute(to: remotePoint)
        controller.tapButton(.right)
    }

    public func handleViewportSinglePanBegan(at remotePoint: CGPoint, controller: PointerController) {
        controller.moveCursorAbsolute(to: remotePoint)
        controller.pressButton(.left, haptic: controller.dragLockEnabled ? .dragGrab : .mouseDown)
    }

    public func handleViewportSinglePanChanged(
        translation: CGPoint,
        velocity: CGPoint,
        absoluteRemote: CGPoint,
        controller: PointerController
    ) {
        controller.moveCursorAbsolute(to: absoluteRemote)
    }

    public func handleViewportSinglePanEnded(controller: PointerController) {
        if controller.isLeftButtonHeld {
            controller.releaseButton(.left, emitShortClickIfStationary: false)
        }
    }

    public func handleViewportLongPressBegan(at remotePoint: CGPoint, controller: PointerController) {
        controller.moveCursorAbsolute(to: remotePoint)
        controller.tapButton(.right)
    }
}
