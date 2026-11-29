import Foundation

/// Template-method base class defining the OS-specific modifier keys, navigation keys,
/// Fn layer, and high-frequency actions that complement the native iOS / third-party keyboard.
open class BaseKeyboardLayout: @unchecked Sendable {
    public init() {}

    open var osKind: RemoteKeyboardOS { .windows }
    open var displayTitle: String { osKind.displayTitle }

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
            KeyboardQuickAction(title: "桌面", symbolName: "macwindow", modifiers: [RemoteKeyboardPresets.leftWin], asciiChar: "d"),
            KeyboardQuickAction(title: "截图", symbolName: "crop", modifiers: [RemoteKeyboardPresets.leftWin, RemoteKeyboardPresets.leftShift], asciiChar: "s"),
            KeyboardQuickAction(title: "任务管理", symbolName: "cpu", modifiers: [RemoteKeyboardPresets.leftCtrl, RemoteKeyboardPresets.leftShift], key: RemoteKeyboardPresets.escape)
        ]
    }
}

// MARK: - Platform Subclasses

public final class WindowsKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .windows }
}

public final class MacOSKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .macOS }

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
            KeyboardQuickAction(title: "聚焦", symbolName: "magnifyingglass", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: " "),
            KeyboardQuickAction(title: "全选", symbolName: "selection.pin.in.out", modifiers: [RemoteKeyboardPresets.leftCmd], asciiChar: "a")
        ]
    }
}

public final class LinuxKeyboardLayout: BaseKeyboardLayout, @unchecked Sendable {
    public override var osKind: RemoteKeyboardOS { .linux }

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

    public override func makeQuickActions() -> [KeyboardQuickAction] {
        [
            KeyboardQuickAction(title: "复制", symbolName: "doc.on.doc", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "c"),
            KeyboardQuickAction(title: "粘贴", symbolName: "doc.on.clipboard", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "v"),
            KeyboardQuickAction(title: "撤销", symbolName: "arrow.uturn.backward", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "z"),
            KeyboardQuickAction(title: "切窗口", symbolName: "rectangle.on.rectangle", modifiers: [RemoteKeyboardPresets.leftAlt], key: RemoteKeyboardPresets.tab),
            KeyboardQuickAction(title: "全选", symbolName: "selection.pin.in.out", modifiers: [RemoteKeyboardPresets.leftCtrl], asciiChar: "a")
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
