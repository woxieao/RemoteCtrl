import Foundation

/// Template-method base class defining the unified 5-row (65%) physical laptop keyboard
/// (spacious full-height keycaps, Inverted-T arrows, full Fn layer F1-F12 / `~ / Home / End / PgUp / PgDn / Ins)
/// and the native iOS keyboard `inputAccessoryView` modifier & shortcut strip.
open class BaseKeyboardLayout: @unchecked Sendable {
    private static let functionKeyOrder: [LogicalKey] = [.f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12]

    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }

    // MARK: - Unified 5-Row (65%) Physical Laptop Layout (Every Row = 14.50u)

    open func makeRows() -> [KeyboardRow] {
        [
            makeNumberRow(),
            makeTopAlphaRow(),
            makeHomeAlphaRow(),
            makeBottomAlphaRow(),
            makeBottomModifierRow()
        ]
    }

    // MARK: - 1:1 Native iOS iPhone 4-Row Compact Keyboard Layout (Hardware Scan Codes)

    open func makeCompactPhoneRows(layer: CompactKeyboardLayer) -> [KeyboardRow] {
        switch layer {
        case .alpha:
            return [
                KeyboardRow(id: "ios-alpha-1", heightWeight: 1.0, items: [
                    .character("q"), .character("w"), .character("e"), .character("r"), .character("t"),
                    .character("y"), .character("u"), .character("i"), .character("o"), .character("p")
                ]),
                KeyboardRow(id: "ios-alpha-2", heightWeight: 1.0, leadingInsetWeight: 0.5, trailingInsetWeight: 0.5, items: [
                    .character("a"), .character("s"), .character("d"), .character("f"), .character("g"),
                    .character("h"), .character("j"), .character("k"), .character("l")
                ]),
                KeyboardRow(id: "ios-alpha-3", heightWeight: 1.0, items: [
                    .modifier(id: "k-ios-shift", label: "", symbolName: "shift", widthWeight: 1.45, key: .leftShift),
                    .character("z"), .character("x"), .character("c"), .character("v"), .character("b"), .character("n"), .character("m"),
                    .special(id: "k-ios-bs", label: "", symbolName: "delete.left", widthWeight: 1.45, key: .backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-123", layerSwitchLabel: "123", layerTarget: .numeric)
            ]

        case .numeric:
            return [
                KeyboardRow(id: "ios-num-1", heightWeight: 1.0, items: [
                    .character("1", label: "1"), .character("2", label: "2"), .character("3", label: "3"),
                    .character("4", label: "4"), .character("5", label: "5"), .character("6", label: "6"),
                    .character("7", label: "7"), .character("8", label: "8"), .character("9", label: "9"),
                    .character("0", label: "0")
                ]),
                KeyboardRow(id: "ios-num-2", heightWeight: 1.0, items: [
                    .character("-", label: "-"), .character("/", label: "/"),
                    .shiftedCharacter(":", baseASCII: ";"), .character(";", label: ";"),
                    .shiftedCharacter("(", baseASCII: "9"), .shiftedCharacter(")", baseASCII: "0"),
                    .shiftedCharacter("$", baseASCII: "4"), .shiftedCharacter("&", baseASCII: "7"),
                    .shiftedCharacter("@", baseASCII: "2"), .shiftedCharacter("\"", baseASCII: "'")
                ]),
                KeyboardRow(id: "ios-num-3", heightWeight: 1.0, items: [
                    .layerKey(id: "k-layer-sym", label: "#+=", target: .symbols, widthWeight: 1.45),
                    .character(".", label: ".", widthWeight: 1.42),
                    .character(",", label: ",", widthWeight: 1.42),
                    .shiftedCharacter("?", baseASCII: "/", widthWeight: 1.42),
                    .shiftedCharacter("!", baseASCII: "1", widthWeight: 1.42),
                    .character("'", label: "'", widthWeight: 1.42),
                    .special(id: "k-ios-bs-num", label: "", symbolName: "delete.left", widthWeight: 1.45, key: .backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-abc", layerSwitchLabel: "ABC", layerTarget: .alpha)
            ]

        case .symbols:
            return [
                KeyboardRow(id: "ios-sym-1", heightWeight: 1.0, items: [
                    .character("[", label: "["), .character("]", label: "]"),
                    .shiftedCharacter("{", baseASCII: "["), .shiftedCharacter("}", baseASCII: "]"),
                    .shiftedCharacter("#", baseASCII: "3"), .shiftedCharacter("%", baseASCII: "5"),
                    .shiftedCharacter("^", baseASCII: "6"), .shiftedCharacter("*", baseASCII: "8"),
                    .shiftedCharacter("+", baseASCII: "="), .character("=", label: "=")
                ]),
                KeyboardRow(id: "ios-sym-2", heightWeight: 1.0, items: [
                    .shiftedCharacter("_", baseASCII: "-"), .character("\\", label: "\\"),
                    .shiftedCharacter("|", baseASCII: "\\"), .shiftedCharacter("~", baseASCII: "`"),
                    .shiftedCharacter("<", baseASCII: ","), .shiftedCharacter(">", baseASCII: "."),
                    .character("`", label: "`"), .shiftedCharacter("$", baseASCII: "4"),
                    .shiftedCharacter("&", baseASCII: "7"), .shiftedCharacter("@", baseASCII: "2")
                ]),
                KeyboardRow(id: "ios-sym-3", heightWeight: 1.0, items: [
                    .layerKey(id: "k-layer-123", label: "123", target: .numeric, widthWeight: 1.45),
                    .character(".", label: ".", widthWeight: 1.42),
                    .character(",", label: ",", widthWeight: 1.42),
                    .shiftedCharacter("?", baseASCII: "/", widthWeight: 1.42),
                    .shiftedCharacter("!", baseASCII: "1", widthWeight: 1.42),
                    .character("'", label: "'", widthWeight: 1.42),
                    .special(id: "k-ios-bs-sym", label: "", symbolName: "delete.left", widthWeight: 1.45, key: .backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-abc", layerSwitchLabel: "ABC", layerTarget: .alpha)
            ]
        }
    }

    private func makeCompactPhoneBottomRow(
        layerSwitchID: String,
        layerSwitchLabel: String,
        layerTarget: CompactKeyboardLayer
    ) -> KeyboardRow {
        let primaryMod: KeyCap = (osKind == .macOS)
            ? .modifier(id: "k-ios-cmd", label: "⌘", widthWeight: 1.15, key: .leftCommand)
            : .modifier(id: "k-ios-ctrl", label: "Ctrl", widthWeight: 1.15, key: .leftControl)
        return KeyboardRow(id: "ios-bottom-\(layerSwitchID)", heightWeight: 1.04, items: [
            .layerKey(id: layerSwitchID, label: layerSwitchLabel, target: layerTarget, widthWeight: 1.45),
            primaryMod,
            .special(id: "k-ios-space", label: "space", widthWeight: 4.95, key: .space, role: .character, repeatable: true),
            .special(id: "k-ios-return", label: "return", widthWeight: 2.45, key: .enter, repeatable: true)
        ])
    }

    open func makeNumberRow() -> KeyboardRow {
        let fKeys = Self.functionKeyOrder
        return KeyboardRow(id: "row-num", heightWeight: 1.0, items: [
            .special(
                id: "k-esc",
                label: "Esc",
                widthWeight: 1.15,
                key: .escape,
                fnKey: .grave,
                fnLabel: "`~"
            ),
            .character("1", label: "1", shiftLabel: "!", fnKey: fKeys[0], fnLabel: "F1"),
            .character("2", label: "2", shiftLabel: "@", fnKey: fKeys[1], fnLabel: "F2"),
            .character("3", label: "3", shiftLabel: "#", fnKey: fKeys[2], fnLabel: "F3"),
            .character("4", label: "4", shiftLabel: "$", fnKey: fKeys[3], fnLabel: "F4"),
            .character("5", label: "5", shiftLabel: "%", fnKey: fKeys[4], fnLabel: "F5"),
            .character("6", label: "6", shiftLabel: "^", fnKey: fKeys[5], fnLabel: "F6"),
            .character("7", label: "7", shiftLabel: "&", fnKey: fKeys[6], fnLabel: "F7"),
            .character("8", label: "8", shiftLabel: "*", fnKey: fKeys[7], fnLabel: "F8"),
            .character("9", label: "9", shiftLabel: "(", fnKey: fKeys[8], fnLabel: "F9"),
            .character("0", label: "0", shiftLabel: ")", fnKey: fKeys[9], fnLabel: "F10"),
            .character("-", label: "-", shiftLabel: "_", fnKey: fKeys[10], fnLabel: "F11"),
            .character("=", label: "=", shiftLabel: "+", fnKey: fKeys[11], fnLabel: "F12"),
            .special(
                id: "k-bs",
                label: "⌫",
                symbolName: "delete.left",
                widthWeight: 1.35,
                key: .backspace,
                repeatable: true
            )
        ])
    }

    open func makeTopAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-qwerty", heightWeight: 1.0, items: [
            .special(id: "k-tab", label: "Tab", symbolName: "arrow.right.to.line", widthWeight: 1.40, key: .tab, repeatable: true),
            .character("q"),
            .character("w"),
            .character("e"),
            .character("r"),
            .character("t"),
            .character("y"),
            .character("u"),
            .character("i"),
            .character("o"),
            .character("p"),
            .character("[", label: "[", shiftLabel: "{"),
            .character("]", label: "]", shiftLabel: "}"),
            .character("\\", label: "\\", shiftLabel: "|", widthWeight: 1.10)
        ])
    }

    open func makeHomeAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-asdf", heightWeight: 1.0, items: [
            KeyCap(id: "k-caps", label: "Caps", widthWeight: 1.65, role: .capsLock, key: .capsLock),
            .character("a"),
            .character("s"),
            .character("d"),
            .character("f"),
            .character("g"),
            .character("h"),
            .character("j"),
            .character("k"),
            .character("l"),
            .character(";", label: ";", shiftLabel: ":"),
            .character("'", label: "'", shiftLabel: "\""),
            .special(
                id: "k-enter",
                label: "Enter",
                symbolName: "return",
                widthWeight: 1.85,
                key: .enter,
                repeatable: true
            )
        ])
    }

    open func makeBottomAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-zxcv", heightWeight: 1.0, items: [
            .modifier(id: "k-lshift", label: "Shift", symbolName: "shift", widthWeight: 2.15, key: .leftShift),
            .character("z"),
            .character("x"),
            .character("c"),
            .character("v"),
            .character("b"),
            .character("n"),
            .character("m"),
            .character(",", label: ",", shiftLabel: "<"),
            .character(".", label: ".", shiftLabel: ">"),
            .character("/", label: "/", shiftLabel: "?"),
            .special(
                id: "k-up",
                label: "↑",
                symbolName: "chevron.up",
                widthWeight: 1.15,
                key: .up,
                fnKey: .pageUp,
                fnLabel: "PgUp",
                role: .navigation,
                repeatable: true
            ),
            .special(
                id: "k-del",
                label: "Del",
                widthWeight: 1.20,
                key: .delete,
                fnKey: .insert,
                fnLabel: "Ins",
                repeatable: true
            )
        ])
    }

    open func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod", heightWeight: 1.08, items: [
            KeyCap(id: "k-fn", label: "Fn", widthWeight: 1.10, role: .fnToggle, modifier: .fn),
            .modifier(id: "k-lctrl", label: "Ctrl", widthWeight: 1.25, key: .leftControl),
            .modifier(id: "k-win", label: "Win", symbolName: "square.grid.2x2.fill", widthWeight: 1.20, key: .leftSuper),
            .modifier(id: "k-lalt", label: "Alt", widthWeight: 1.20, key: .leftAlt),
            .special(id: "k-space", label: "", widthWeight: 6.25, key: .space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
        ])
    }

    fileprivate func makeLeftArrowKey() -> KeyCap {
        .special(
            id: "k-left",
            label: "←",
            symbolName: "chevron.left",
            widthWeight: 1.15,
            key: .left,
            fnKey: .home,
            fnLabel: "Home",
            role: .navigation,
            repeatable: true
        )
    }

    fileprivate func makeDownArrowKey() -> KeyCap {
        .special(
            id: "k-down",
            label: "↓",
            symbolName: "chevron.down",
            widthWeight: 1.15,
            key: .down,
            fnKey: .pageDown,
            fnLabel: "PgDn",
            role: .navigation,
            repeatable: true
        )
    }

    fileprivate func makeRightArrowKey() -> KeyCap {
        .special(
            id: "k-right",
            label: "→",
            symbolName: "chevron.right",
            widthWeight: 1.20,
            key: .right,
            fnKey: .end,
            fnLabel: "End",
            role: .navigation,
            repeatable: true
        )
    }

    // MARK: - Native iOS System Keyboard Accessory Bar Items

    open func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", key: .escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", key: .tab),
            .modifier(label: "Ctrl", key: .leftControl),
            .modifier(label: "Win", symbolName: "square.grid.2x2.fill", key: .leftSuper),
            .modifier(label: "Alt", key: .leftAlt),
            .modifier(label: "Shift", symbolName: "shift", key: .leftShift),
            .special(label: "Del", symbolName: "delete.right", key: .delete),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }

    open func makeNavigationKeys() -> [KeyCap] {
        [
            .special(label: "←", symbolName: "chevron.left", key: .left, role: .navigation),
            .special(label: "↑", symbolName: "chevron.up", key: .up, role: .navigation),
            .special(label: "↓", symbolName: "chevron.down", key: .down, role: .navigation),
            .special(label: "→", symbolName: "chevron.right", key: .right, role: .navigation)
        ]
    }

    open func makeFunctionKeys() -> [KeyCap] {
        var keys: [KeyCap] = [KeyCap(id: "fn-back", label: "返回", role: .fnToggle)]
        keys.append(contentsOf: Self.functionKeyOrder.enumerated().map { index, key in
            KeyCap.special(label: "F\(index + 1)", key: key)
        })
        keys.append(contentsOf: [
            .special(label: "Home", key: .home, role: .navigation),
            .special(label: "End", key: .end, role: .navigation),
            .special(label: "PgUp", key: .pageUp, role: .navigation),
            .special(label: "PgDn", key: .pageDown, role: .navigation),
            .special(label: "Ins", key: .insert)
        ])
        return keys
    }

    open func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "复制", symbolName: "doc.on.doc", shortcut: .copy),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", shortcut: .paste),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", shortcut: .undo),
            KeyboardQuickAction(title: "切窗口", symbolName: "rectangle.on.rectangle", shortcut: .quickWindowSwitch),
            KeyboardQuickAction(title: "桌面", symbolName: "macwindow", shortcut: .showDesktop)
        ]
    }
}

// MARK: - Platform Subclasses

final class WindowsKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    override var osKind: RemoteKeyboardOS { .windows }
}

final class MacOSKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    override var osKind: RemoteKeyboardOS { .macOS }

    override func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod-mac", heightWeight: 1.08, items: [
            KeyCap(id: "k-fn", label: "fn", widthWeight: 1.10, role: .fnToggle, modifier: .fn),
            .modifier(id: "k-lctrl", label: "⌃", symbolName: "control", widthWeight: 1.20, key: .leftControl),
            .modifier(id: "k-lopt", label: "⌥", symbolName: "option", widthWeight: 1.20, key: .leftAlt),
            .modifier(id: "k-lcmd", label: "⌘", symbolName: "command", widthWeight: 1.30, key: .leftCommand),
            .special(id: "k-space", label: "", widthWeight: 6.20, key: .space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
        ])
    }

    override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "esc", key: .escape),
            .special(label: "⇥", symbolName: "arrow.right.to.line", key: .tab),
            .modifier(label: "⌘", symbolName: "command", key: .leftCommand),
            .modifier(label: "⌥", symbolName: "option", key: .leftAlt),
            .modifier(label: "⌃", symbolName: "control", key: .leftControl),
            .modifier(label: "⇧", symbolName: "shift", key: .leftShift),
            KeyCap(id: "fn-toggle", label: "fn", role: .fnToggle)
        ]
    }

    override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "拷贝", symbolName: "doc.on.doc", shortcut: .copy),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", shortcut: .paste),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", shortcut: .undo),
            KeyboardQuickAction(title: "切应用", symbolName: "rectangle.on.rectangle", shortcut: .quickWindowSwitch),
            KeyboardQuickAction(title: "聚焦", symbolName: "magnifyingglass", shortcut: .spotlight)
        ]
    }
}

final class LinuxKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    override var osKind: RemoteKeyboardOS { .linux }

    override func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod-linux", heightWeight: 1.08, items: [
            KeyCap(id: "k-fn", label: "Fn", widthWeight: 1.10, role: .fnToggle, modifier: .fn),
            .modifier(id: "k-lctrl", label: "Ctrl", widthWeight: 1.25, key: .leftControl),
            .modifier(id: "k-super", label: "Super", symbolName: "command.square", widthWeight: 1.20, key: .leftSuper),
            .modifier(id: "k-lalt", label: "Alt", widthWeight: 1.20, key: .leftAlt),
            .special(id: "k-space", label: "", widthWeight: 6.25, key: .space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
        ])
    }

    override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", key: .escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", key: .tab),
            .modifier(label: "Ctrl", key: .leftControl),
            .modifier(label: "Super", symbolName: "command.square", key: .leftSuper),
            .modifier(label: "Alt", key: .leftAlt),
            .modifier(label: "Shift", symbolName: "shift", key: .leftShift),
            .special(label: "Del", symbolName: "delete.right", key: .delete),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }
}

final class TerminalKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    override var osKind: RemoteKeyboardOS { .terminal }

    override func makeModifierKeys() -> [KeyCap] {
        [
            .special(label: "Esc", key: .escape),
            .special(label: "Tab", symbolName: "arrow.right.to.line", key: .tab),
            .modifier(label: "Ctrl", key: .leftControl),
            .modifier(label: "Alt", key: .leftAlt),
            .symbol("|"), .symbol("~"), .symbol("/"), .symbol("-"), .symbol("_"), .symbol("\\"),
            KeyCap(id: "fn-toggle", label: "Fn", role: .fnToggle)
        ]
    }

    override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "中断 ^C", symbolName: "stop.circle", shortcut: .terminalInterrupt),
            KeyboardQuickAction(title: "清屏 ^L", symbolName: "sparkles", shortcut: .terminalClear),
            KeyboardQuickAction(title: "退出 ^D", symbolName: "eject", shortcut: .terminalEOF),
            KeyboardQuickAction(title: "挂起 ^Z", symbolName: "pause.circle", shortcut: .terminalSuspend)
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
