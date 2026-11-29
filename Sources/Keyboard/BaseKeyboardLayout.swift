import Foundation

/// Template-method base class defining an authentic laptop QWERTY keyboard structure
/// with SF Symbol vector icons and an OS-tailored quick-action strip above the keys.
open class BaseKeyboardLayout: @unchecked Sendable {
    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }
    open var displayTitle: String { osKind.displayTitle }

    // Subclass customization hooks
    open var escapeLabel: String { "Esc" }
    open var returnLabel: String { "Enter" }
    open var fnLabel: String { "Fn" }

    /// Optional extra strip above the number row (used by Terminal layout for shell symbols).
    open func makeAuxiliaryRow() -> [KeyCap]? { nil }

    /// High-frequency OS actions shown in the Touch Bar strip directly above the keyboard.
    open func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "复制", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z"),
            KeyboardQuickAction(title: "切窗口", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftAlt], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "桌面", symbolName: "macwindow", modifiers: [RemoteKeyboardPresets.leftWin], asciiChar: "d"),
            KeyboardQuickAction(title: "截图", symbolName: "crop", modifiers: [RemoteKeyboardPresets.leftWin, RemoteKeyboardPresets.leftShift], asciiChar: "s"),
            KeyboardQuickAction(title: "任务管理", symbolName: "cpu", modifiers: [RemoteKeyboardPresets.leftCtrl, RemoteKeyboardPresets.leftShift], key: RemoteKeyboardPresets.escape)
        ]
    }

    /// Bottom row containing OS-authentic modifier order + Globe(IME) + Space + Fn + Arrow cluster.
    open func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.25),
            .modifier(label: "Win", symbolName: "square.grid.2x2.fill", descriptor: RemoteKeyboardPresets.leftWin, weight: 1.15),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt, weight: 1.15),
            KeyCap(id: "ime-toggle", label: "中", symbolName: "globe", widthWeight: 1.05, role: .imeToggle),
            KeyCap(id: "space", label: "", widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: fnLabel, widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", symbolName: "chevron.left", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", symbolName: "chevron.down", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", symbolName: "chevron.right", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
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
            .special(label: "⌫", symbolName: "delete.left", descriptor: RemoteKeyboardPresets.backspace, weight: 1.45)
        ]
    }

    public func makeTopLetterRow() -> [KeyCap] {
        [
            .special(label: "Tab", symbolName: "arrow.right.to.line", descriptor: RemoteKeyboardPresets.tab, weight: 1.35),
            .char("q"), .char("w"), .char("e"), .char("r"), .char("t"),
            .char("y"), .char("u"), .char("i"), .char("o"), .char("p"),
            .char("[", shifted: "{"),
            .char("]", shifted: "}")
        ]
    }

    public func makeHomeLetterRow() -> [KeyCap] {
        [
            KeyCap(id: "caps", label: "Caps", symbolName: "capslock", widthWeight: 1.5, role: .capsLock, descriptor: RemoteKeyboardPresets.capsLock),
            .char("a"), .char("s"), .char("d"), .char("f"), .char("g"),
            .char("h"), .char("j"), .char("k"), .char("l"),
            .char(";", shifted: ":"),
            .special(label: returnLabel, symbolName: "return", descriptor: RemoteKeyboardPresets.enter, weight: 1.75)
        ]
    }

    public func makeBottomLetterRow() -> [KeyCap] {
        [
            .modifier(label: "Shift", symbolName: "shift", descriptor: RemoteKeyboardPresets.leftShift, weight: 1.75),
            .char("z"), .char("x"), .char("c"), .char("v"), .char("b"),
            .char("n"), .char("m"),
            .char(",", shifted: "<"),
            .char(".", shifted: ">"),
            .char("/", shifted: "?"),
            .special(label: "↑", symbolName: "chevron.up", descriptor: RemoteKeyboardPresets.up, role: .navigation, weight: 1.1)
        ]
    }

    private func makeFnRow1() -> [KeyCap] {
        var row: [KeyCap] = [.special(label: escapeLabel, descriptor: RemoteKeyboardPresets.escape, weight: 1.15)]
        row.append(contentsOf: RemoteKeyboardPresets.functionKeys.prefix(6).map {
            KeyCap.special(label: $0.label, descriptor: $0, weight: 1.0)
        })
        row.append(.special(label: "⌫", symbolName: "delete.left", descriptor: RemoteKeyboardPresets.backspace, weight: 1.4))
        return row
    }

    private func makeFnRow2() -> [KeyCap] {
        var row: [KeyCap] = RemoteKeyboardPresets.functionKeys.suffix(6).map {
            KeyCap.special(label: $0.label, descriptor: $0, weight: 1.0)
        }
        row.append(.special(label: "Del", symbolName: "delete.right", descriptor: RemoteKeyboardPresets.deleteKey, weight: 1.15))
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
            .special(label: "↑", symbolName: "chevron.up", descriptor: RemoteKeyboardPresets.up, role: .navigation, weight: 1.05)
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
    public override var returnLabel: String { "return" }
    public override var fnLabel: String { "fn" }

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "拷贝", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "z"),
            KeyboardQuickAction(title: "切应用", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftCmd], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "聚焦", symbolName: "magnifyingglass", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: " "),
            KeyboardQuickAction(title: "全选", symbolName: "selection.pin.in.out", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "a")
        ]
    }

    public override func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "⌃", symbolName: "control", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.1),
            .modifier(label: "⌥", symbolName: "option", descriptor: RemoteKeyboardPresets.leftOption, weight: 1.1),
            .modifier(label: "⌘", symbolName: "command", descriptor: RemoteKeyboardPresets.leftCmd, weight: 1.35),
            KeyCap(id: "ime-toggle", label: "中", symbolName: "globe", widthWeight: 1.05, role: .imeToggle),
            KeyCap(id: "space", label: "", widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: fnLabel, widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", symbolName: "chevron.left", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", symbolName: "chevron.down", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", symbolName: "chevron.right", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }
}

public final class LinuxKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .linux }

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "复制", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z"),
            KeyboardQuickAction(title: "切窗口", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftAlt], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "全选", symbolName: "selection.pin.in.out", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "a")
        ]
    }

    public override func makeBottomRow() -> [KeyCap] {
        [
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl, weight: 1.25),
            .modifier(label: "Super", symbolName: "command.square", descriptor: RemoteKeyboardPresets.superKey, weight: 1.15),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt, weight: 1.15),
            KeyCap(id: "ime-toggle", label: "中", symbolName: "globe", widthWeight: 1.05, role: .imeToggle),
            KeyCap(id: "space", label: "", widthWeight: 4.1, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: fnLabel, widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", symbolName: "chevron.left", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", symbolName: "chevron.down", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", symbolName: "chevron.right", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
        ]
    }
}

public final class TerminalKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .terminal }

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "中断 ^C", symbolName: "stop.circle", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c", terminalByte: 0x03),
            KeyboardQuickAction(title: "清屏 ^L", symbolName: "sparkles", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "l", terminalByte: 0x0C),
            KeyboardQuickAction(title: "退出 ^D", symbolName: "eject", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "d", terminalByte: 0x04),
            KeyboardQuickAction(title: "挂起 ^Z", symbolName: "pause.circle", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z", terminalByte: 0x1A),
            KeyboardQuickAction(title: "补全", symbolName: "arrow.right.to.line", key: RemoteKeyboardPresets.tab)
        ]
    }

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
            KeyCap(id: "ime-toggle", label: "中", symbolName: "globe", widthWeight: 1.05, role: .imeToggle),
            KeyCap(id: "space", label: "", widthWeight: 4.55, role: .space, descriptor: RemoteKeyboardPresets.space, character: " "),
            KeyCap(id: "fn-toggle", label: fnLabel, widthWeight: 1.05, role: .fnToggle),
            .special(label: "←", symbolName: "chevron.left", descriptor: RemoteKeyboardPresets.left, role: .navigation, weight: 0.95),
            .special(label: "↓", symbolName: "chevron.down", descriptor: RemoteKeyboardPresets.down, role: .navigation, weight: 0.95),
            .special(label: "→", symbolName: "chevron.right", descriptor: RemoteKeyboardPresets.right, role: .navigation, weight: 0.95)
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
