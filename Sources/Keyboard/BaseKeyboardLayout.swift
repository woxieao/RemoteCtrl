import Foundation

/// Template-method base class defining both:
/// 1. The 1:1 6-row physical laptop keyboard (pure hardware scancodes driving remote OS IME directly).
/// 2. The native iOS keyboard `inputAccessoryView` modifier & shortcut strip.
open class BaseKeyboardLayout: @unchecked Sendable {
    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }
    open var displayTitle: String { osKind.displayTitle }

    // MARK: - 1:1 Standard 6-Row Physical Laptop Layout (Every Row = 14.65u)

    open func makeLaptopRows() -> [KeyboardRow] {
        [
            makeFunctionRow(),
            makeNumberRow(),
            makeTopAlphaRow(),
            makeHomeAlphaRow(),
            makeBottomAlphaRow(),
            makeBottomModifierRow()
        ]
    }

    open func makeFunctionRow() -> KeyboardRow {
        var items: [KeyboardRowItem] = [
            .single(.special(id: "row1-esc", label: "Esc", widthWeight: 1.15, descriptor: RemoteKeyboardPresets.escape))
        ]
        for fk in RemoteKeyboardPresets.functionKeys {
            items.append(.single(.special(id: "row1-\(fk.label)", label: fk.label, widthWeight: 1.0, descriptor: fk, role: .navigation)))
        }
        items.append(
            .single(.special(
                id: "row1-del",
                label: "Del",
                widthWeight: 1.50,
                descriptor: RemoteKeyboardPresets.deleteKey,
                fnDescriptor: RemoteKeyboardPresets.insertKey,
                fnLabel: "Ins",
                repeatable: true
            ))
        )
        return KeyboardRow(id: "row-fn", heightWeight: 0.72, items: items)
    }

    open func makeNumberRow() -> KeyboardRow {
        KeyboardRow(id: "row-num", heightWeight: 1.0, items: [
            .single(.character("`", label: "`", shiftLabel: "~")),
            .single(.character("1", label: "1", shiftLabel: "!")),
            .single(.character("2", label: "2", shiftLabel: "@")),
            .single(.character("3", label: "3", shiftLabel: "#")),
            .single(.character("4", label: "4", shiftLabel: "$")),
            .single(.character("5", label: "5", shiftLabel: "%")),
            .single(.character("6", label: "6", shiftLabel: "^")),
            .single(.character("7", label: "7", shiftLabel: "&")),
            .single(.character("8", label: "8", shiftLabel: "*")),
            .single(.character("9", label: "9", shiftLabel: "(")),
            .single(.character("0", label: "0", shiftLabel: ")")),
            .single(.character("-", label: "-", shiftLabel: "_")),
            .single(.character("=", label: "=", shiftLabel: "+")),
            .single(.special(
                id: "row2-bs",
                label: "⌫",
                symbolName: "delete.left",
                widthWeight: 1.65,
                descriptor: RemoteKeyboardPresets.backspace,
                repeatable: true
            ))
        ])
    }

    open func makeTopAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-qwerty", heightWeight: 1.0, items: [
            .single(.special(id: "row3-tab", label: "Tab", symbolName: "arrow.right.to.line", widthWeight: 1.45, descriptor: RemoteKeyboardPresets.tab, repeatable: true)),
            .single(.character("q")),
            .single(.character("w")),
            .single(.character("e")),
            .single(.character("r")),
            .single(.character("t")),
            .single(.character("y")),
            .single(.character("u")),
            .single(.character("i")),
            .single(.character("o")),
            .single(.character("p")),
            .single(.character("[", label: "[", shiftLabel: "{")),
            .single(.character("]", label: "]", shiftLabel: "}")),
            .single(.character("\\", label: "\\", shiftLabel: "|", widthWeight: 1.20))
        ])
    }

    open func makeHomeAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-asdf", heightWeight: 1.0, items: [
            .single(KeyCap(id: "row4-caps", label: "Caps", widthWeight: 1.70, role: .capsLock, descriptor: RemoteKeyboardPresets.capsLock)),
            .single(.character("a")),
            .single(.character("s")),
            .single(.character("d")),
            .single(.character("f")),
            .single(.character("g")),
            .single(.character("h")),
            .single(.character("j")),
            .single(.character("k")),
            .single(.character("l")),
            .single(.character(";", label: ";", shiftLabel: ":")),
            .single(.character("'", label: "'", shiftLabel: "\"")),
            .single(.special(
                id: "row4-enter",
                label: "Enter",
                symbolName: "return",
                widthWeight: 1.95,
                descriptor: RemoteKeyboardPresets.enter,
                repeatable: true
            ))
        ])
    }

    open func makeBottomAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-zxcv", heightWeight: 1.0, items: [
            .single(.modifier(id: "row5-lshift", label: "Shift", symbolName: "shift", widthWeight: 2.20, descriptor: RemoteKeyboardPresets.leftShift)),
            .single(.character("z")),
            .single(.character("x")),
            .single(.character("c")),
            .single(.character("v")),
            .single(.character("b")),
            .single(.character("n")),
            .single(.character("m")),
            .single(.character(",", label: ",", shiftLabel: "<")),
            .single(.character(".", label: ".", shiftLabel: ">")),
            .single(.character("/", label: "/", shiftLabel: "?")),
            .single(.modifier(id: "row5-rshift", label: "Shift", symbolName: "shift", widthWeight: 2.45, descriptor: RemoteKeyboardPresets.rightShift))
        ])
    }

    open func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod", heightWeight: 1.08, items: [
            .single(KeyCap(id: "row6-fn", label: "Fn", widthWeight: 1.00, role: .fnToggle)),
            .single(.modifier(id: "row6-lctrl", label: "Ctrl", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftCtrl)),
            .single(.modifier(id: "row6-win", label: "Win", symbolName: "square.grid.2x2.fill", widthWeight: 1.10, descriptor: RemoteKeyboardPresets.leftWin)),
            .single(.modifier(id: "row6-lalt", label: "Alt", widthWeight: 1.10, descriptor: RemoteKeyboardPresets.leftAlt)),
            .single(.special(id: "row6-space", label: "", widthWeight: 5.15, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true)),
            .single(.modifier(id: "row6-ralt", label: "Alt", widthWeight: 1.05, descriptor: RemoteKeyboardPresets.rightAlt)),
            .single(.modifier(id: "row6-rctrl", label: "Ctrl", widthWeight: 1.05, descriptor: RemoteKeyboardPresets.rightCtrl)),
            makeLeftArrowItem(),
            makeStackedUpDownArrowItem(),
            makeRightArrowItem()
        ])
    }

    public func makeLeftArrowItem() -> KeyboardRowItem {
        .single(.special(
            id: "row6-left",
            label: "←",
            symbolName: "chevron.left",
            widthWeight: 1.0,
            descriptor: RemoteKeyboardPresets.left,
            fnDescriptor: RemoteKeyboardPresets.home,
            fnLabel: "Hm",
            role: .navigation,
            repeatable: true
        ))
    }

    public func makeStackedUpDownArrowItem() -> KeyboardRowItem {
        .stacked(
            top: .special(
                id: "row6-up",
                label: "↑",
                symbolName: "chevron.up",
                widthWeight: 1.0,
                descriptor: RemoteKeyboardPresets.up,
                fnDescriptor: RemoteKeyboardPresets.pageUp,
                fnLabel: "PU",
                role: .navigation,
                repeatable: true
            ),
            bottom: .special(
                id: "row6-down",
                label: "↓",
                symbolName: "chevron.down",
                widthWeight: 1.0,
                descriptor: RemoteKeyboardPresets.down,
                fnDescriptor: RemoteKeyboardPresets.pageDown,
                fnLabel: "PD",
                role: .navigation,
                repeatable: true
            ),
            widthWeight: 1.0
        )
    }

    public func makeRightArrowItem() -> KeyboardRowItem {
        .single(.special(
            id: "row6-right",
            label: "→",
            symbolName: "chevron.right",
            widthWeight: 1.0,
            descriptor: RemoteKeyboardPresets.right,
            fnDescriptor: RemoteKeyboardPresets.end,
            fnLabel: "End",
            role: .navigation,
            repeatable: true
        ))
    }

    // MARK: - Native iOS System Keyboard Accessory Bar Items

    open func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", descriptor: RemoteKeyboardPresets.escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", descriptor: RemoteKeyboardPresets.tab),
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(label: "Win", symbolName: "square.grid.2x2.fill", descriptor: RemoteKeyboardPresets.leftWin),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt),
            .modifier(label: "Shift", symbolName: "shift", descriptor: RemoteKeyboardPresets.leftShift),
            .special(label: "Del", symbolName: "delete.right", descriptor: RemoteKeyboardPresets.deleteKey),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }

    open func makeNavigationKeys() -> [KeyCap] {
        [
            .special(label: "←", symbolName: "chevron.left", descriptor: RemoteKeyboardPresets.left, role: .navigation),
            .special(label: "↑", symbolName: "chevron.up", descriptor: RemoteKeyboardPresets.up, role: .navigation),
            .special(label: "↓", symbolName: "chevron.down", descriptor: RemoteKeyboardPresets.down, role: .navigation),
            .special(label: "→", symbolName: "chevron.right", descriptor: RemoteKeyboardPresets.right, role: .navigation)
        ]
    }

    open func makeFunctionKeys() -> [KeyCap] {
        var keys: [KeyCap] = [KeyCap(id: "fn-back", label: "返回", role: .fnToggle)]
        keys.append(contentsOf: RemoteKeyboardPresets.functionKeys.map {
            KeyCap.special(label: $0.label, descriptor: $0)
        })
        keys.append(contentsOf: [
            .special(label: "Home", descriptor: RemoteKeyboardPresets.home, role: .navigation),
            .special(label: "End", descriptor: RemoteKeyboardPresets.end, role: .navigation),
            .special(label: "PgUp", descriptor: RemoteKeyboardPresets.pageUp, role: .navigation),
            .special(label: "PgDn", descriptor: RemoteKeyboardPresets.pageDown, role: .navigation),
            .special(label: "Ins", descriptor: RemoteKeyboardPresets.insertKey)
        ])
        return keys
    }

    open func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "复制", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z"),
            KeyboardQuickAction(title: "切窗口", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftAlt], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "桌面", symbolName: "macwindow", modifiers: [RemoteKeyboardPresets.leftWin], asciiChar: "d")
        ]
    }
}

// MARK: - Platform Subclasses

public final class WindowsKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .windows }
}

public final class MacOSKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .macOS }

    public override func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod-mac", heightWeight: 1.08, items: [
            .single(KeyCap(id: "row6-fn", label: "fn", widthWeight: 1.00, role: .fnToggle)),
            .single(.modifier(id: "row6-lctrl", label: "⌃", symbolName: "control", widthWeight: 1.15, descriptor: RemoteKeyboardPresets.leftCtrl)),
            .single(.modifier(id: "row6-lopt", label: "⌥", symbolName: "option", widthWeight: 1.15, descriptor: RemoteKeyboardPresets.leftOption)),
            .single(.modifier(id: "row6-lcmd", label: "⌘", symbolName: "command", widthWeight: 1.25, descriptor: RemoteKeyboardPresets.leftCmd)),
            .single(.special(id: "row6-space", label: "", widthWeight: 5.00, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true)),
            .single(.modifier(id: "row6-rcmd", label: "⌘", symbolName: "command", widthWeight: 1.10, descriptor: RemoteKeyboardPresets.rightCmd)),
            .single(.modifier(id: "row6-ropt", label: "⌥", symbolName: "option", widthWeight: 1.00, descriptor: RemoteKeyboardPresets.rightOption)),
            makeLeftArrowItem(),
            makeStackedUpDownArrowItem(),
            makeRightArrowItem()
        ])
    }

    public override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "esc", descriptor: RemoteKeyboardPresets.escape),
            .special(label: "⇥", symbolName: "arrow.right.to.line", descriptor: RemoteKeyboardPresets.tab),
            .modifier(label: "⌘", symbolName: "command", descriptor: RemoteKeyboardPresets.leftCmd),
            .modifier(label: "⌥", symbolName: "option", descriptor: RemoteKeyboardPresets.leftOption),
            .modifier(label: "⌃", symbolName: "control", descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(label: "⇧", symbolName: "shift", descriptor: RemoteKeyboardPresets.leftShift),
            KeyCap(id: "fn-toggle", label: "fn", role: .fnToggle)
        ]
    }

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "拷贝", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "z"),
            KeyboardQuickAction(title: "切应用", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftCmd], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "聚焦", symbolName: "magnifyingglass", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: " ")
        ]
    }
}

public final class LinuxKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .linux }

    public override func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod-linux", heightWeight: 1.08, items: [
            .single(KeyCap(id: "row6-fn", label: "Fn", widthWeight: 1.00, role: .fnToggle)),
            .single(.modifier(id: "row6-lctrl", label: "Ctrl", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftCtrl)),
            .single(.modifier(id: "row6-super", label: "Super", symbolName: "command.square", widthWeight: 1.10, descriptor: RemoteKeyboardPresets.superKey)),
            .single(.modifier(id: "row6-lalt", label: "Alt", widthWeight: 1.10, descriptor: RemoteKeyboardPresets.leftAlt)),
            .single(.special(id: "row6-space", label: "", widthWeight: 5.15, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true)),
            .single(.modifier(id: "row6-ralt", label: "Alt", widthWeight: 1.05, descriptor: RemoteKeyboardPresets.rightAlt)),
            .single(.modifier(id: "row6-rctrl", label: "Ctrl", widthWeight: 1.05, descriptor: RemoteKeyboardPresets.rightCtrl)),
            makeLeftArrowItem(),
            makeStackedUpDownArrowItem(),
            makeRightArrowItem()
        ])
    }

    public override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", descriptor: RemoteKeyboardPresets.escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", descriptor: RemoteKeyboardPresets.tab),
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(label: "Super", symbolName: "command.square", descriptor: RemoteKeyboardPresets.superKey),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt),
            .modifier(label: "Shift", symbolName: "shift", descriptor: RemoteKeyboardPresets.leftShift),
            .special(label: "Del", symbolName: "delete.right", descriptor: RemoteKeyboardPresets.deleteKey),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }
}

public final class TerminalKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .terminal }

    public override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", descriptor: RemoteKeyboardPresets.escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", descriptor: RemoteKeyboardPresets.tab),
            .modifier(label: "Ctrl", descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(label: "Alt", descriptor: RemoteKeyboardPresets.leftAlt),
            .symbol("|"), .symbol("~"), .symbol("/"), .symbol("-"), .symbol("_"), .symbol("\\"),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "中断 ^C", symbolName: "stop.circle", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c", terminalByte: 0x03),
            KeyboardQuickAction(title: "清屏 ^L", symbolName: "sparkles", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "l", terminalByte: 0x0C),
            KeyboardQuickAction(title: "退出 ^D", symbolName: "eject", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "d", terminalByte: 0x04),
            KeyboardQuickAction(title: "挂起 ^Z", symbolName: "pause.circle", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z", terminalByte: 0x1A)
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
