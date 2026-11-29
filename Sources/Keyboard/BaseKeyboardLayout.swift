import Foundation

/// Template-method base class defining a true laptop QWERTY keyboard structure.
/// Platform subclasses override only the OS-specific labels, modifier keys, and auxiliary rows.
open class BaseKeyboardLayout: @unchecked Sendable {
    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }
    open var displayTitle: String { osKind.displayTitle }

    // Subclass customization hooks
    open var escapeLabel: String { "Esc" }
    open var tabLabel: String { "Tab" }
    open var capsLabel: String { "Caps" }
    open var shiftLabel: String { "Shift" }
    open var backspaceLabel: String { "⌫" }
    open var returnLabel: String { "Enter" }
    open var spaceLabel: String { "Space" }

    /// Optional extra strip above the number row (used by Terminal layout for shell symbols).
    open func makeAuxiliaryRow() -> [KeyCap]? { nil }

    /// Bottom row containing OS-authentic modifier order + IME toggle + Space + Arrow cluster.
    open func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.25),
            .modifier(label: "Win", descriptor: RemoteKeyboardPresets.leftWin, weight: 1.15),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt, weight: 1.15),
            KeyCap(id: "ime-toggle", label: "中", widthWeight: 1.0, role: .imeToggle),
            KeyCap(id: "space", label: spaceLabel, widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: "Fn", widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }

    public final func rows(for layer: KeyboardLayer) -> [[KeyCap]] {
        switch layer {
        case .primary:
            var result: [[KeyCap]] = []
            if let aux = makeAuxiliaryRow() {
                result.append(aux)
            }
            result.append(makeNumberRow())
            result.append(makeTopLetterRow())
            result.append(makeHomeLetterRow())
            result.append(makeBottomLetterRow())
            result.append(makeBottomRow())
            return result
        case .fn:
            return [
                makeFnRow1(),
                makeFnRow2(),
                makeSymbolRow(),
                makeEditingNavRow(),
                makeBottomRow()
            ]
        }
    }

    // MARK: - Shared Standard Laptop Rows

    public func makeNumberRow() -> [KeyCap] {
        [
            .special(label: escapeLabel, descriptor: RemoteKeyboardPresets.escape, weight: 1.15),
            .char("1", shifted: "!"),
            .char("2", shifted: "@"),
            .char("3", shifted: "#"),
            .char("4", shifted: "$"),
            .char("5", shifted: "%"),
            .char("6", shifted: "^"),
            .char("7", shifted: "&"),
            .char("8", shifted: "*"),
            .char("9", shifted: "("),
            .char("0", shifted: ")"),
            .char("-", shifted: "_"),
            .special(label: backspaceLabel, descriptor: RemoteKeyboardPresets.backspace, weight: 1.45)
        ]
    }

    public func makeTopLetterRow() -> [KeyCap] {
        [
            .special(label: tabLabel, descriptor: RemoteKeyboardPresets.tab, weight: 1.35),
            .char("q"), .char("w"), .char("e"), .char("r"), .char("t"),
            .char("y"), .char("u"), .char("i"), .char("o"), .char("p"),
            .char("[", shifted: "{"),
            .char("]", shifted: "}")
        ]
    }

    public func makeHomeLetterRow() -> [KeyCap] {
        [
            KeyCap(id: "caps", label: capsLabel, widthWeight: 1.5, role: .capsLock, descriptor: RemoteKeyboardPresets.capsLock),
            .char("a"), .char("s"), .char("d"), .char("f"), .char("g"),
            .char("h"), .char("j"), .char("k"), .char("l"),
            .char(";", shifted: ":"),
            .special(label: returnLabel, descriptor: RemoteKeyboardPresets.enter, weight: 1.75)
        ]
    }

    public func makeBottomLetterRow() -> [KeyCap] {
        [
            .modifier(label: shiftLabel, descriptor: RemoteKeyboardPresets.leftShift, weight: 1.75),
            .char("z"), .char("x"), .char("c"), .char("v"), .char("b"),
            .char("n"), .char("m"),
            .char(",", shifted: "<"),
            .char(".", shifted: ">"),
            .char("/", shifted: "?"),
            .special(label: "↑", descriptor: RemoteKeyboardPresets.up, role: .navigation, weight: 1.1)
        ]
    }

    private func makeFnRow1() -> [KeyCap] {
        var row: [KeyCap] = [.special(label: escapeLabel, descriptor: RemoteKeyboardPresets.escape, weight: 1.15)]
        row.append(contentsOf: RemoteKeyboardPresets.functionKeys.prefix(6).map {
            KeyCap.special(label: $0.label, descriptor: $0, weight: 1.0)
        })
        row.append(.special(label: backspaceLabel, descriptor: RemoteKeyboardPresets.backspace, weight: 1.4))
        return row
    }

    private func makeFnRow2() -> [KeyCap] {
        var row: [KeyCap] = RemoteKeyboardPresets.functionKeys.suffix(6).map {
            KeyCap.special(label: $0.label, descriptor: $0, weight: 1.0)
        }
        row.append(.special(label: "Del", descriptor: RemoteKeyboardPresets.deleteKey, weight: 1.15))
        row.append(.special(label: "Ins", descriptor: RemoteKeyboardPresets.insertKey, weight: 1.1))
        return row
    }

    private func makeSymbolRow() -> [KeyCap] {
        [
            .char("`", shifted: "~"),
            .char("=", shifted: "+"),
            .char("\\", shifted: "|"),
            .char("'", shifted: "\""),
            .char("-", shifted: "_"),
            .char("[", shifted: "{"),
            .char("]", shifted: "}"),
            .char("/", shifted: "?")
        ]
    }

    private func makeEditingNavRow() -> [KeyCap] {
        [
            .special(label: "Home", descriptor: RemoteKeyboardPresets.home, role: .navigation, weight: 1.3),
            .special(label: "End", descriptor: RemoteKeyboardPresets.end, role: .navigation, weight: 1.3),
            .special(label: "PgUp", descriptor: RemoteKeyboardPresets.pageUp, role: .navigation, weight: 1.3),
            .special(label: "PgDn", descriptor: RemoteKeyboardPresets.pageDown, role: .navigation, weight: 1.3),
            .special(label: "↑", descriptor: RemoteKeyboardPresets.up, role: .navigation, weight: 1.05)
        ]
    }
}

// MARK: - Platform Subclasses

public final class WindowsKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .windows }
}

public final class MacOSKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .macOS }
    public override var escapeLabel: String { "esc" }
    public override var tabLabel: String { "⇥" }
    public override var capsLabel: String { "⇪" }
    public override var shiftLabel: String { "⇧" }
    public override var returnLabel: String { "return" }

    public override func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "⌃", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.1),
            .modifier(label: "⌥", descriptor: RemoteKeyboardPresets.leftOption, weight: 1.1),
            .modifier(label: "⌘", descriptor: RemoteKeyboardPresets.leftCmd, weight: 1.35),
            KeyCap(id: "ime-toggle", label: "中", widthWeight: 1.0, role: .imeToggle),
            KeyCap(id: "space", label: spaceLabel, widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: "fn", widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }
}

public final class LinuxKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .linux }

    public override func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.25),
            .modifier(label: "Super", descriptor: RemoteKeyboardPresets.superKey, weight: 1.2),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt, weight: 1.1),
            KeyCap(id: "ime-toggle", label: "中", widthWeight: 1.0, role: .imeToggle),
            KeyCap(id: "space", label: spaceLabel, widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: "Fn", widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }
}

public final class TerminalKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .terminal }
    public override var returnLabel: String { "↵" }

    public override func makeAuxiliaryRow() -> [KeyCap]? {
        [
            .char("|"), .char("~"), .char("/"), .char("-"), .char("_"),
            .char("\\"), .char("$"), .char("`"), .char("{"), .char("}")
        ]
    }

    public override func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.4),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt, weight: 1.25),
            KeyCap(id: "ime-toggle", label: "中", widthWeight: 1.0, role: .imeToggle),
            KeyCap(id: "space", label: spaceLabel, widthWeight: 4.6, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: "Fn", widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }
}

public enum KeyboardLayoutFactory {
    public static func make(for os: RemoteKeyboardOS) -> BaseKeyboardLayout {
        switch os {
        case .windows: WindowsKeyboardLayout()
        case .macOS: MacOSKeyboardLayout()
        case .linux: LinuxKeyboardLayout()
        case .terminal: TerminalKeyboardLayout()
        }
    }
}
