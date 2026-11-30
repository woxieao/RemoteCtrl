import Foundation

/// Protocol-agnostic remote shortcut mapped per target operating system.
public enum RemoteShortcut: Hashable, Sendable {
    case windowSwitchBegin(forward: Bool)
    case windowSwitchStep(forward: Bool)
    case windowSwitchEnd
    case quickWindowSwitch
    case taskView
    case showDesktop
    case paste
    case copy
    case undo
    case spotlight
    case terminalInterrupt
    case terminalClear
    case terminalEOF
    case terminalSuspend

    /// Modifier held open across an interactive Alt+Tab / Cmd+Tab session (`nil` for terminal).
    public static func windowSwitchModifier(for os: RemoteKeyboardOS) -> LogicalKey? {
        switch os {
        case .windows, .linux:
            .leftAlt
        case .macOS:
            .leftCommand
        case .terminal:
            nil
        }
    }

    /// Produces the ordered wire-agnostic `RemoteInput` sequence for `os`, skipping press/release of modifiers already in `heldModifiers`.
    public func inputs(for os: RemoteKeyboardOS, heldModifiers: Set<LogicalKey> = []) -> [RemoteInput] {
        switch self {
        case let .windowSwitchBegin(forward):
            guard let mod = Self.windowSwitchModifier(for: os) else { return [] }
            var out: [RemoteInput] = []
            if !heldModifiers.contains(mod) {
                out.append(.key(mod, down: true))
            }
            out += Self.chord(.tab, modifiers: forward ? [] : [.leftShift], heldModifiers: heldModifiers)
            return out

        case let .windowSwitchStep(forward):
            guard Self.windowSwitchModifier(for: os) != nil else { return [] }
            return Self.chord(.tab, modifiers: forward ? [] : [.leftShift], heldModifiers: heldModifiers)

        case .windowSwitchEnd:
            guard let mod = Self.windowSwitchModifier(for: os) else { return [] }
            return heldModifiers.contains(mod) ? [] : [.key(mod, down: false)]

        case .quickWindowSwitch:
            guard let mod = Self.windowSwitchModifier(for: os) else { return [] }
            return Self.chord(.tab, modifiers: [mod], heldModifiers: heldModifiers)

        case .taskView:
            switch os {
            case .windows:
                return Self.chord(.tab, modifiers: [.leftSuper], heldModifiers: heldModifiers)
            case .macOS:
                return Self.chord(.up, modifiers: [.leftControl], heldModifiers: heldModifiers)
            case .linux:
                return Self.chord(.leftSuper, modifiers: [], heldModifiers: heldModifiers)
            case .terminal:
                return []
            }

        case .showDesktop:
            switch os {
            case .windows, .linux:
                return Self.chord(.d, modifiers: [.leftSuper], heldModifiers: heldModifiers)
            case .macOS:
                return Self.chord(.down, modifiers: [.leftControl], heldModifiers: heldModifiers)
            case .terminal:
                return []
            }

        case .paste:
            let mod: LogicalKey = (os == .macOS) ? .leftCommand : .leftControl
            return Self.chord(.v, modifiers: [mod], heldModifiers: heldModifiers)

        case .copy:
            let mod: LogicalKey = (os == .macOS) ? .leftCommand : .leftControl
            return Self.chord(.c, modifiers: [mod], heldModifiers: heldModifiers)

        case .undo:
            let mod: LogicalKey = (os == .macOS) ? .leftCommand : .leftControl
            return Self.chord(.z, modifiers: [mod], heldModifiers: heldModifiers)

        case .spotlight:
            switch os {
            case .macOS:
                return Self.chord(.space, modifiers: [.leftCommand], heldModifiers: heldModifiers)
            case .windows:
                return Self.chord(.s, modifiers: [.leftSuper], heldModifiers: heldModifiers)
            case .linux:
                return Self.chord(.leftSuper, modifiers: [], heldModifiers: heldModifiers)
            case .terminal:
                return []
            }

        case .terminalInterrupt:
            return Self.chord(.c, modifiers: [.leftControl], heldModifiers: heldModifiers)

        case .terminalClear:
            return Self.chord(.l, modifiers: [.leftControl], heldModifiers: heldModifiers)

        case .terminalEOF:
            return Self.chord(.d, modifiers: [.leftControl], heldModifiers: heldModifiers)

        case .terminalSuspend:
            return Self.chord(.z, modifiers: [.leftControl], heldModifiers: heldModifiers)
        }
    }

    private static func chord(
        _ key: LogicalKey,
        modifiers: [LogicalKey],
        heldModifiers: Set<LogicalKey>
    ) -> [RemoteInput] {
        let transient = modifiers.filter { !heldModifiers.contains($0) }
        var out: [RemoteInput] = transient.map { .key($0, down: true) }
        out.append(.key(key, down: true))
        out.append(.key(key, down: false))
        out += transient.reversed().map { .key($0, down: false) }
        return out
    }
}
