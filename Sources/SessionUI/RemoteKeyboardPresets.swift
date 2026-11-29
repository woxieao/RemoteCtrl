import Foundation

public struct ShortcutPreset: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let modifier: RemoteKeyDescriptor
    public let asciiChar: Character
    public let terminalByte: UInt8?

    public init(
        title: String,
        modifier: RemoteKeyDescriptor,
        asciiChar: Character,
        terminalByte: UInt8? = nil
    ) {
        self.id = "\(title)-\(asciiChar)"
        self.title = title
        self.modifier = modifier
        self.asciiChar = asciiChar
        self.terminalByte = terminalByte
    }
}

public enum RemoteKeyboardPresets {
    // Common special keys carrying RDP Scancode, X11 KeySym (VNC/ARD), and ANSI escape (SSH)
    public static let escape = RemoteKeyDescriptor(label: "Esc", rdpScancode: 0x01, x11KeySym: 0xFF1B, ansiSequence: "\u{1B}")
    public static let tab = RemoteKeyDescriptor(label: "Tab", rdpScancode: 0x0F, x11KeySym: 0xFF09, ansiSequence: "\t", isFocusJumpKey: true)
    public static let leftCtrl = RemoteKeyDescriptor(label: "Ctrl", rdpScancode: 0x1D, x11KeySym: 0xFFE3, isModifier: true)
    public static let leftAlt = RemoteKeyDescriptor(label: "Alt", rdpScancode: 0x38, x11KeySym: 0xFFE9, isModifier: true)
    public static let leftOption = RemoteKeyDescriptor(id: "opt", label: "⌥ Opt", rdpScancode: 0x38, x11KeySym: 0xFFE9, isModifier: true)
    public static let leftShift = RemoteKeyDescriptor(label: "Shift", rdpScancode: 0x2A, x11KeySym: 0xFFE1, isModifier: true)
    public static let leftWin = RemoteKeyDescriptor(label: "Win", rdpScancode: 0x5B, rdpExtended: true, x11KeySym: 0xFFEB, isModifier: true, isFocusJumpKey: true)
    public static let leftCmd = RemoteKeyDescriptor(id: "cmd", label: "⌘ Cmd", rdpScancode: 0x5B, rdpExtended: true, x11KeySym: 0xFFE7, isModifier: true, isFocusJumpKey: true)
    public static let superKey = RemoteKeyDescriptor(id: "super", label: "Super", rdpScancode: 0x5B, rdpExtended: true, x11KeySym: 0xFFEB, isModifier: true, isFocusJumpKey: true)

    public static let backspace = RemoteKeyDescriptor(label: "⌫", rdpScancode: 0x0E, x11KeySym: 0xFF08, ansiSequence: "\u{7F}")
    public static let enter = RemoteKeyDescriptor(label: "↵", rdpScancode: 0x1C, x11KeySym: 0xFF0D, ansiSequence: "\r")
    public static let deleteKey = RemoteKeyDescriptor(label: "Del", rdpScancode: 0x53, rdpExtended: true, x11KeySym: 0xFFFF, ansiSequence: "\u{1B}[3~")

    public static let up = RemoteKeyDescriptor(label: "↑", rdpScancode: 0x48, rdpExtended: true, x11KeySym: 0xFF52, ansiSequence: "\u{1B}[A")
    public static let down = RemoteKeyDescriptor(label: "↓", rdpScancode: 0x50, rdpExtended: true, x11KeySym: 0xFF54, ansiSequence: "\u{1B}[B")
    public static let left = RemoteKeyDescriptor(label: "←", rdpScancode: 0x4B, rdpExtended: true, x11KeySym: 0xFF51, ansiSequence: "\u{1B}[D")
    public static let right = RemoteKeyDescriptor(label: "→", rdpScancode: 0x4D, rdpExtended: true, x11KeySym: 0xFF53, ansiSequence: "\u{1B}[C")
    public static let home = RemoteKeyDescriptor(label: "Home", rdpScancode: 0x47, rdpExtended: true, x11KeySym: 0xFF50, ansiSequence: "\u{1B}[H")
    public static let end = RemoteKeyDescriptor(label: "End", rdpScancode: 0x4F, rdpExtended: true, x11KeySym: 0xFF57, ansiSequence: "\u{1B}[F")

    public static let functionKeys: [RemoteKeyDescriptor] = [
        RemoteKeyDescriptor(label: "F1", rdpScancode: 0x3B, x11KeySym: 0xFFBE, ansiSequence: "\u{1B}OP"),
        RemoteKeyDescriptor(label: "F2", rdpScancode: 0x3C, x11KeySym: 0xFFBF, ansiSequence: "\u{1B}OQ"),
        RemoteKeyDescriptor(label: "F3", rdpScancode: 0x3D, x11KeySym: 0xFFC0, ansiSequence: "\u{1B}OR"),
        RemoteKeyDescriptor(label: "F4", rdpScancode: 0x3E, x11KeySym: 0xFFC1, ansiSequence: "\u{1B}OS"),
        RemoteKeyDescriptor(label: "F5", rdpScancode: 0x3F, x11KeySym: 0xFFC2, ansiSequence: "\u{1B}[15~"),
        RemoteKeyDescriptor(label: "F6", rdpScancode: 0x40, x11KeySym: 0xFFC3, ansiSequence: "\u{1B}[17~"),
        RemoteKeyDescriptor(label: "F7", rdpScancode: 0x41, x11KeySym: 0xFFC4, ansiSequence: "\u{1B}[18~"),
        RemoteKeyDescriptor(label: "F8", rdpScancode: 0x42, x11KeySym: 0xFFC5, ansiSequence: "\u{1B}[19~"),
        RemoteKeyDescriptor(label: "F9", rdpScancode: 0x43, x11KeySym: 0xFFC6, ansiSequence: "\u{1B}[20~"),
        RemoteKeyDescriptor(label: "F10", rdpScancode: 0x44, x11KeySym: 0xFFC7, ansiSequence: "\u{1B}[21~"),
        RemoteKeyDescriptor(label: "F11", rdpScancode: 0x57, x11KeySym: 0xFFC8, ansiSequence: "\u{1B}[23~"),
        RemoteKeyDescriptor(label: "F12", rdpScancode: 0x58, x11KeySym: 0xFFC9, ansiSequence: "\u{1B}[24~")
    ]

    public static let navRow: [RemoteKeyDescriptor] = [left, up, down, right, deleteKey, home, end]

    public static let terminalSymbols: [String] = ["|", "~", "/", "-", "_", "`", "{", "}", "[", "]", "$", "&"]

    public static func modifierRow(for os: RemoteKeyboardOS) -> [RemoteKeyDescriptor] {
        switch os {
        case .windows:
            return [escape, tab, leftCtrl, leftAlt, leftWin, leftShift]
        case .macOS:
            return [escape, tab, leftCmd, leftOption, leftCtrl, leftShift]
        case .linux:
            return [escape, tab, leftCtrl, leftAlt, superKey, leftShift]
        case .terminal:
            return [escape, tab, leftCtrl, leftAlt]
        }
    }

    public static func shortcuts(for os: RemoteKeyboardOS) -> [ShortcutPreset] {
        switch os {
        case .windows, .linux:
            return [
                ShortcutPreset(title: "复制", modifier: leftCtrl, asciiChar: "c"),
                ShortcutPreset(title: "粘贴", modifier: leftCtrl, asciiChar: "v"),
                ShortcutPreset(title: "全选", modifier: leftCtrl, asciiChar: "a"),
                ShortcutPreset(title: "地址栏", modifier: leftCtrl, asciiChar: "l"),
                ShortcutPreset(title: "搜索", modifier: leftCtrl, asciiChar: "f")
            ]
        case .macOS:
            return [
                ShortcutPreset(title: "⌘C", modifier: leftCmd, asciiChar: "c"),
                ShortcutPreset(title: "⌘V", modifier: leftCmd, asciiChar: "v"),
                ShortcutPreset(title: "⌘A", modifier: leftCmd, asciiChar: "a"),
                ShortcutPreset(title: "⌘L", modifier: leftCmd, asciiChar: "l"),
                ShortcutPreset(title: "聚焦搜索", modifier: leftCmd, asciiChar: " ")
            ]
        case .terminal:
            return [
                ShortcutPreset(title: "Ctrl+C", modifier: leftCtrl, asciiChar: "c", terminalByte: 0x03),
                ShortcutPreset(title: "Ctrl+D", modifier: leftCtrl, asciiChar: "d", terminalByte: 0x04),
                ShortcutPreset(title: "Ctrl+L", modifier: leftCtrl, asciiChar: "l", terminalByte: 0x0C),
                ShortcutPreset(title: "Ctrl+Z", modifier: leftCtrl, asciiChar: "z", terminalByte: 0x1A)
            ]
        }
    }

    public static func rdpScancode(forASCII char: Character) -> UInt16? {
        switch char.lowercased() {
        case "a": 0x1E
        case "b": 0x30
        case "c": 0x2E
        case "d": 0x20
        case "e": 0x12
        case "f": 0x21
        case "g": 0x22
        case "h": 0x23
        case "i": 0x17
        case "j": 0x24
        case "k": 0x25
        case "l": 0x26
        case "m": 0x32
        case "n": 0x31
        case "o": 0x18
        case "p": 0x19
        case "q": 0x10
        case "r": 0x13
        case "s": 0x1F
        case "t": 0x14
        case "u": 0x16
        case "v": 0x2F
        case "w": 0x11
        case "x": 0x2D
        case "y": 0x15
        case "z": 0x2C
        case "1": 0x02
        case "2": 0x03
        case "3": 0x04
        case "4": 0x05
        case "5": 0x06
        case "6": 0x07
        case "7": 0x08
        case "8": 0x09
        case "9": 0x0A
        case "0": 0x0B
        case " ": 0x39
        default: nil
        }
    }
}
