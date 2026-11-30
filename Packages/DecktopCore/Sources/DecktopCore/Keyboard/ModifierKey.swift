import Foundation

public enum ModifierSide: Hashable, Sendable {
    case left
    case right
}

/// Abstract modifier role shared by the self-drawn hardware keyboard and the iOS system keyboard accessory strip.
public enum ModifierKey: CaseIterable, Hashable, Sendable {
    case ctrl
    case shift
    case alt
    case meta
    case fn

    public init?(logicalKey: LogicalKey) {
        switch logicalKey {
        case .leftControl, .rightControl:
            self = .ctrl
        case .leftShift, .rightShift:
            self = .shift
        case .leftAlt, .rightAlt:
            self = .alt
        case .leftSuper, .leftCommand, .rightCommand:
            self = .meta
        default:
            return nil
        }
    }

    /// Maps the modifier to its wire-level `LogicalKey` for the target OS (`nil` for local `fn` layer).
    public func logicalKey(for os: RemoteKeyboardOS = .windows, side: ModifierSide = .left) -> LogicalKey? {
        switch (self, side) {
        case (.ctrl, .left): .leftControl
        case (.ctrl, .right): .rightControl
        case (.shift, .left): .leftShift
        case (.shift, .right): .rightShift
        case (.alt, .left): .leftAlt
        case (.alt, .right): .rightAlt
        case (.meta, .left): os == .macOS ? .leftCommand : .leftSuper
        case (.meta, .right): os == .macOS ? .rightCommand : .leftSuper
        case (.fn, _): nil
        }
    }

    /// Shift (Windows IME toggle) and Windows/Linux Super (Start Menu / Overview) emit a solo tap when tapped while latched.
    public func firesSoloTapOnSecondTap(for os: RemoteKeyboardOS) -> Bool {
        switch self {
        case .shift:
            true
        case .meta:
            os != .macOS
        case .ctrl, .alt, .fn:
            false
        }
    }
}
