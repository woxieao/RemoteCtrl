import Foundation

/// Template-method base class defining the unified 5-row (65%) physical laptop keyboard
/// (spacious full-height keycaps, Inverted-T arrows, full Fn layer F1-F12 / `~ / Home / End / PgUp / PgDn / Ins)
/// and the native iOS keyboard `inputAccessoryView` modifier & shortcut strip.
open class BaseKeyboardLayout: @unchecked Sendable {
    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }
    open var displayTitle: String { osKind.displayTitle }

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
                    .modifier(id: "k-ios-shift", label: "", symbolName: "shift", widthWeight: 1.45, descriptor: RemoteKeyboardPresets.leftShift),
                    .character("z"), .character("x"), .character("c"), .character("v"), .character("b"), .character("n"), .character("m"),
                    .special(id: "k-ios-bs", label: "", symbolName: "delete.left", widthWeight: 1.45, descriptor: RemoteKeyboardPresets.backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-123", layerSwitchLabel: "123")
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
                    .layerKey(id: "k-layer-sym", label: "#+=", widthWeight: 1.45),
                    .character(".", label: ".", widthWeight: 1.42),
                    .character(",", label: ",", widthWeight: 1.42),
                    .shiftedCharacter("?", baseASCII: "/", widthWeight: 1.42),
                    .shiftedCharacter("!", baseASCII: "1", widthWeight: 1.42),
                    .character("'", label: "'", widthWeight: 1.42),
                    .special(id: "k-ios-bs-num", label: "", symbolName: "delete.left", widthWeight: 1.45, descriptor: RemoteKeyboardPresets.backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-abc", layerSwitchLabel: "ABC")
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
                    .layerKey(id: "k-layer-123", label: "123", widthWeight: 1.45),
                    .character(".", label: ".", widthWeight: 1.42),
                    .character(",", label: ",", widthWeight: 1.42),
                    .shiftedCharacter("?", baseASCII: "/", widthWeight: 1.42),
                    .shiftedCharacter("!", baseASCII: "1", widthWeight: 1.42),
                    .character("'", label: "'", widthWeight: 1.42),
                    .special(id: "k-ios-bs-sym", label: "", symbolName: "delete.left", widthWeight: 1.45, descriptor: RemoteKeyboardPresets.backspace, repeatable: true)
                ]),
                makeCompactPhoneBottomRow(layerSwitchID: "k-layer-abc", layerSwitchLabel: "ABC")
            ]
        }
    }

    private func makeCompactPhoneBottomRow(layerSwitchID: String, layerSwitchLabel: String) -> KeyboardRow {
        let primaryMod: KeyCap = (osKind == .macOS)
            ? .modifier(id: "k-ios-cmd", label: "⌘", widthWeight: 1.15, descriptor: RemoteKeyboardPresets.leftCmd)
            : .modifier(id: "k-ios-ctrl", label: "Ctrl", widthWeight: 1.15, descriptor: RemoteKeyboardPresets.leftCtrl)
        return KeyboardRow(id: "ios-bottom-\(layerSwitchID)", heightWeight: 1.04, items: [
            .layerKey(id: layerSwitchID, label: layerSwitchLabel, widthWeight: 1.45),
            primaryMod,
            .special(id: "k-ios-space", label: "space", widthWeight: 4.95, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true),
            .special(id: "k-ios-return", label: "return", widthWeight: 2.45, descriptor: RemoteKeyboardPresets.enter, repeatable: true)
        ])
    }

    open func makeNumberRow() -> KeyboardRow {
        let fKeys = RemoteKeyboardPresets.functionKeys
        return KeyboardRow(id: "row-num", heightWeight: 1.0, items: [
            .special(
                id: "k-esc",
                label: "Esc",
                widthWeight: 1.15,
                descriptor: RemoteKeyboardPresets.escape,
                fnDescriptor: RemoteKeyboardPresets.physicalKey(forASCII: "`"),
                fnLabel: "`~"
            ),
            .character("1", label: "1", shiftLabel: "!", fnDescriptor: fKeys[0], fnLabel: "F1"),
            .character("2", label: "2", shiftLabel: "@", fnDescriptor: fKeys[1], fnLabel: "F2"),
            .character("3", label: "3", shiftLabel: "#", fnDescriptor: fKeys[2], fnLabel: "F3"),
            .character("4", label: "4", shiftLabel: "$", fnDescriptor: fKeys[3], fnLabel: "F4"),
            .character("5", label: "5", shiftLabel: "%", fnDescriptor: fKeys[4], fnLabel: "F5"),
            .character("6", label: "6", shiftLabel: "^", fnDescriptor: fKeys[5], fnLabel: "F6"),
            .character("7", label: "7", shiftLabel: "&", fnDescriptor: fKeys[6], fnLabel: "F7"),
            .character("8", label: "8", shiftLabel: "*", fnDescriptor: fKeys[7], fnLabel: "F8"),
            .character("9", label: "9", shiftLabel: "(", fnDescriptor: fKeys[8], fnLabel: "F9"),
            .character("0", label: "0", shiftLabel: ")", fnDescriptor: fKeys[9], fnLabel: "F10"),
            .character("-", label: "-", shiftLabel: "_", fnDescriptor: fKeys[10], fnLabel: "F11"),
            .character("=", label: "=", shiftLabel: "+", fnDescriptor: fKeys[11], fnLabel: "F12"),
            .special(
                id: "k-bs",
                label: "⌫",
                symbolName: "delete.left",
                widthWeight: 1.35,
                descriptor: RemoteKeyboardPresets.backspace,
                repeatable: true
            )
        ])
    }

    open func makeTopAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-qwerty", heightWeight: 1.0, items: [
            .special(id: "k-tab", label: "Tab", symbolName: "arrow.right.to.line", widthWeight: 1.40, descriptor: RemoteKeyboardPresets.tab, repeatable: true),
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
            KeyCap(id: "k-caps", label: "Caps", widthWeight: 1.65, role: .capsLock, descriptor: RemoteKeyboardPresets.capsLock),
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
                descriptor: RemoteKeyboardPresets.enter,
                repeatable: true
            )
        ])
    }

    open func makeBottomAlphaRow() -> KeyboardRow {
        KeyboardRow(id: "row-zxcv", heightWeight: 1.0, items: [
            .modifier(id: "k-lshift", label: "Shift", symbolName: "shift", widthWeight: 2.15, descriptor: RemoteKeyboardPresets.leftShift),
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
                descriptor: RemoteKeyboardPresets.up,
                fnDescriptor: RemoteKeyboardPresets.pageUp,
                fnLabel: "PgUp",
                role: .navigation,
                repeatable: true
            ),
            .special(
                id: "k-del",
                label: "Del",
                widthWeight: 1.20,
                descriptor: RemoteKeyboardPresets.deleteKey,
                fnDescriptor: RemoteKeyboardPresets.insertKey,
                fnLabel: "Ins",
                repeatable: true
            )
        ])
    }

    open func makeBottomModifierRow() -> KeyboardRow {
        KeyboardRow(id: "row-mod", heightWeight: 1.08, items: [
            KeyCap(id: "k-fn", label: "Fn", widthWeight: 1.10, role: .fnToggle),
            .modifier(id: "k-lctrl", label: "Ctrl", widthWeight: 1.25, descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(id: "k-win", label: "Win", symbolName: "square.grid.2x2.fill", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftWin),
            .modifier(id: "k-lalt", label: "Alt", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftAlt),
            .special(id: "k-space", label: "", widthWeight: 6.25, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
        ])
    }

    public func makeLeftArrowKey() -> KeyCap {
        .special(
            id: "k-left",
            label: "←",
            symbolName: "chevron.left",
            widthWeight: 1.15,
            descriptor: RemoteKeyboardPresets.left,
            fnDescriptor: RemoteKeyboardPresets.home,
            fnLabel: "Home",
            role: .navigation,
            repeatable: true
        )
    }

    public func makeDownArrowKey() -> KeyCap {
        .special(
            id: "k-down",
            label: "↓",
            symbolName: "chevron.down",
            widthWeight: 1.15,
            descriptor: RemoteKeyboardPresets.down,
            fnDescriptor: RemoteKeyboardPresets.pageDown,
            fnLabel: "PgDn",
            role: .navigation,
            repeatable: true
        )
    }

    public func makeRightArrowKey() -> KeyCap {
        .special(
            id: "k-right",
            label: "→",
            symbolName: "chevron.right",
            widthWeight: 1.20,
            descriptor: RemoteKeyboardPresets.right,
            fnDescriptor: RemoteKeyboardPresets.end,
            fnLabel: "End",
            role: .navigation,
            repeatable: true
        )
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
            KeyCap(id: "k-fn", label: "fn", widthWeight: 1.10, role: .fnToggle),
            .modifier(id: "k-lctrl", label: "⌃", symbolName: "control", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(id: "k-lopt", label: "⌥", symbolName: "option", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftOption),
            .modifier(id: "k-lcmd", label: "⌘", symbolName: "command", widthWeight: 1.30, descriptor: RemoteKeyboardPresets.leftCmd),
            .special(id: "k-space", label: "", widthWeight: 6.20, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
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
            KeyCap(id: "k-fn", label: "Fn", widthWeight: 1.10, role: .fnToggle),
            .modifier(id: "k-lctrl", label: "Ctrl", widthWeight: 1.25, descriptor: RemoteKeyboardPresets.leftCtrl),
            .modifier(id: "k-super", label: "Super", symbolName: "command.square", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.superKey),
            .modifier(id: "k-lalt", label: "Alt", widthWeight: 1.20, descriptor: RemoteKeyboardPresets.leftAlt),
            .special(id: "k-space", label: "", widthWeight: 6.25, descriptor: RemoteKeyboardPresets.space, role: .character, repeatable: true),
            makeLeftArrowKey(),
            makeDownArrowKey(),
            makeRightArrowKey()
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
