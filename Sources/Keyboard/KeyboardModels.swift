import CoreGraphics
import Foundation

public enum KeyboardLayer: Sendable {
    case primary
    case fn
}

public enum ModifierLatchState: Sendable {
    case off
    case oneShot
    case locked

    public var isActive: Bool { self != .off }
}

/// Visual & behavioral phase of a hardware keyboard modifier (Ctrl / Alt / Win / Shift / Fn).
public enum HardwareModifierPhase: Sendable, Equatable {
    case off
    /// Single-tap sticky: highlighted blue/cyan, armed for the next key and auto-released upon execution.
    case latched
    /// Held simultaneously while tapping another key or scrolling: releases cleanly on finger lift.
    case holding
    /// Long-press locked (>= 360ms): mechanical lock haptic + white border + top-right lock icon; stays active until tapped again.
    case locked

    public var isActive: Bool { self != .off }
}

public enum KeyCapRole: Sendable {
    case character
    case modifier
    case action
    case navigation
    case symbol
    case fnToggle
    case capsLock
}

public struct KeyCap: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let shiftLabel: String?
    public let symbolName: String?
    public let widthWeight: CGFloat
    public let role: KeyCapRole
    public let descriptor: RemoteKeyDescriptor?
    public let fnDescriptor: RemoteKeyDescriptor?
    public let fnLabel: String?
    public let text: String?
    public let repeatable: Bool

    public init(
        id: String? = nil,
        label: String,
        shiftLabel: String? = nil,
        symbolName: String? = nil,
        widthWeight: CGFloat = 1.0,
        role: KeyCapRole,
        descriptor: RemoteKeyDescriptor? = nil,
        fnDescriptor: RemoteKeyDescriptor? = nil,
        fnLabel: String? = nil,
        text: String? = nil,
        repeatable: Bool = false
    ) {
        self.id = id ?? "\(role)-\(label)-\(symbolName ?? "")-\(widthWeight)"
        self.label = label
        self.shiftLabel = shiftLabel
        self.symbolName = symbolName
        self.widthWeight = widthWeight
        self.role = role
        self.descriptor = descriptor
        self.fnDescriptor = fnDescriptor
        self.fnLabel = fnLabel
        self.text = text
        self.repeatable = repeatable
    }

    public var isModifierOrFn: Bool {
        role == .modifier || role == .fnToggle
    }

    public var isSingleASCIILetter: Bool {
        guard role == .character, shiftLabel == nil, let ch = text?.first, text?.count == 1 else {
            return false
        }
        return ch.isASCII && ch.isLetter
    }

    public static func character(
        _ char: Character,
        label: String? = nil,
        shiftLabel: String? = nil,
        widthWeight: CGFloat = 1.0,
        fnDescriptor: RemoteKeyDescriptor? = nil,
        fnLabel: String? = nil
    ) -> KeyCap {
        let primary = label ?? String(char).uppercased()
        return KeyCap(
            id: "char-\(char)",
            label: primary,
            shiftLabel: shiftLabel,
            widthWeight: widthWeight,
            role: .character,
            descriptor: RemoteKeyboardPresets.physicalKey(forASCII: char),
            fnDescriptor: fnDescriptor,
            fnLabel: fnLabel,
            text: String(char),
            repeatable: true
        )
    }

    public static func modifier(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        widthWeight: CGFloat = 1.0,
        descriptor: RemoteKeyDescriptor
    ) -> KeyCap {
        KeyCap(
            id: id ?? "mod-\(descriptor.id)",
            label: label,
            symbolName: symbolName,
            widthWeight: widthWeight,
            role: .modifier,
            descriptor: descriptor,
            repeatable: false
        )
    }

    public static func special(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        widthWeight: CGFloat = 1.0,
        descriptor: RemoteKeyDescriptor,
        fnDescriptor: RemoteKeyDescriptor? = nil,
        fnLabel: String? = nil,
        role: KeyCapRole = .action,
        repeatable: Bool = false
    ) -> KeyCap {
        KeyCap(
            id: id ?? "spec-\(descriptor.id)-\(label)",
            label: label,
            symbolName: symbolName,
            widthWeight: widthWeight,
            role: role,
            descriptor: descriptor,
            fnDescriptor: fnDescriptor,
            fnLabel: fnLabel,
            repeatable: repeatable
        )
    }

    public static func symbol(_ text: String) -> KeyCap {
        KeyCap(id: "sym-\(text)", label: text, role: .symbol, text: text, repeatable: true)
    }
}

public struct KeyboardRow: Identifiable, Sendable {
    public let id: String
    public let heightWeight: CGFloat
    public let items: [KeyCap]

    public init(id: String, heightWeight: CGFloat = 1.0, items: [KeyCap]) {
        self.id = id
        self.heightWeight = heightWeight
        self.items = items
    }
}

/// High-frequency OS shortcut rendered in the native iOS keyboard's inputAccessoryView.
public struct KeyboardQuickAction: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let modifiers: [RemoteKeyDescriptor]
    public let key: RemoteKeyDescriptor?
    public let asciiChar: Character?
    public let terminalByte: UInt8?

    public init(
        id: String? = nil,
        title: String,
        symbolName: String,
        modifiers: [RemoteKeyDescriptor] = [],
        key: RemoteKeyDescriptor? = nil,
        asciiChar: Character? = nil,
        terminalByte: UInt8? = nil
    ) {
        self.id = id ?? "\(title)-\(symbolName)"
        self.title = title
        self.symbolName = symbolName
        self.modifiers = modifiers
        self.key = key
        self.asciiChar = asciiChar
        self.terminalByte = terminalByte
    }
}
