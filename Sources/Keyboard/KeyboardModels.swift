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

public enum KeyCapRole: Sendable {
    case modifier
    case action
    case navigation
    case symbol
    case fnToggle
}

public struct KeyCap: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let symbolName: String?
    public let role: KeyCapRole
    public let descriptor: RemoteKeyDescriptor?
    public let text: String?

    public init(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        role: KeyCapRole,
        descriptor: RemoteKeyDescriptor? = nil,
        text: String? = nil
    ) {
        self.id = id ?? "\(role)-\(label)-\(symbolName ?? "")"
        self.label = label
        self.symbolName = symbolName
        self.role = role
        self.descriptor = descriptor
        self.text = text
    }

    public static func modifier(
        label: String,
        symbolName: String? = nil,
        descriptor: RemoteKeyDescriptor
    ) -> KeyCap {
        KeyCap(label: label, symbolName: symbolName, role: .modifier, descriptor: descriptor)
    }

    public static func special(
        label: String,
        symbolName: String? = nil,
        descriptor: RemoteKeyDescriptor,
        role: KeyCapRole = .action
    ) -> KeyCap {
        KeyCap(label: label, symbolName: symbolName, role: role, descriptor: descriptor)
    }

    public static func symbol(_ text: String) -> KeyCap {
        KeyCap(id: "sym-\(text)", label: text, role: .symbol, text: text)
    }
}

/// High-frequency OS shortcut rendered alongside modifier keys above the native iOS keyboard.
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
