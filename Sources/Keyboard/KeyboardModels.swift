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
    case character
    case modifier
    case capsLock
    case action
    case navigation
    case space
    case fnToggle
    case imeToggle
}

public struct KeyCap: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let symbolName: String?
    public let shiftedLabel: String?
    public let widthWeight: CGFloat
    public let role: KeyCapRole
    public let descriptor: RemoteKeyDescriptor?
    public let character: Character?
    public let shiftedCharacter: Character?

    public init(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        shiftedLabel: String? = nil,
        widthWeight: CGFloat = 1.0,
        role: KeyCapRole,
        descriptor: RemoteKeyDescriptor? = nil,
        character: Character? = nil,
        shiftedCharacter: Character? = nil
    ) {
        self.id = id ?? "\(role)-\(label)-\(symbolName ?? "")"
        self.label = label
        self.symbolName = symbolName
        self.shiftedLabel = shiftedLabel
        self.widthWeight = widthWeight
        self.role = role
        self.descriptor = descriptor
        self.character = character
        self.shiftedCharacter = shiftedCharacter
    }

    public static func char(
        _ ch: Character,
        shifted: Character? = nil,
        weight: CGFloat = 1.0
    ) -> KeyCap {
        let lower = String(ch)
        let upper = shifted.map(String.init) ?? (ch.isLetter ? lower.uppercased() : nil)
        return KeyCap(
            id: "char-\(lower)",
            label: ch.isLetter ? lower.uppercased() : lower,
            shiftedLabel: ch.isLetter ? nil : upper,
            widthWeight: weight,
            role: .character,
            character: ch,
            shiftedCharacter: shifted ?? (ch.isLetter ? Character(lower.uppercased()) : nil)
        )
    }

    public static func special(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        descriptor: RemoteKeyDescriptor,
        role: KeyCapRole = .action,
        weight: CGFloat = 1.2
    ) -> KeyCap {
        KeyCap(
            id: id ?? "spec-\(label)-\(descriptor.id)",
            label: label,
            symbolName: symbolName,
            widthWeight: weight,
            role: role,
            descriptor: descriptor
        )
    }

    public static func modifier(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        descriptor: RemoteKeyDescriptor,
        weight: CGFloat = 1.25
    ) -> KeyCap {
        KeyCap(
            id: id ?? "mod-\(label)-\(descriptor.id)",
            label: label,
            symbolName: symbolName,
            widthWeight: weight,
            role: .modifier,
            descriptor: descriptor
        )
    }
}

/// High-frequency shortcut action rendered in the sleek Touch Bar strip above the keyboard.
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
