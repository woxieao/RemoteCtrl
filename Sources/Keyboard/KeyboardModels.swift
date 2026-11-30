import CoreGraphics
import Foundation

public enum KeyboardLayer: Sendable {
    case primary
    case fn
}

/// Primary self-drawn keyboard layout density:
/// - `.full65`: Default 5-row 65% physical laptop keyboard showcasing full remote ergonomics.
/// - `.compactPhone`: 1:1 native iOS iPhone 4-row keyboard replica sending real hardware scan codes.
public enum KeyboardDensityMode: String, CaseIterable, Identifiable, Sendable {
    case full65 = "full65"
    case compactPhone = "compactPhone"

    public var id: String { rawValue }
}

public enum CompactKeyboardLayer: Sendable, Equatable {
    case alpha
    case numeric
    case symbols
}

public enum KeyCapRole: Sendable {
    case character
    case modifier
    case action
    case navigation
    case symbol
    case fnToggle
    case capsLock
    case layerSwitch
}

public struct KeyCap: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let shiftLabel: String?
    public let symbolName: String?
    public let widthWeight: CGFloat
    public let role: KeyCapRole
    public let key: LogicalKey?
    public let fnKey: LogicalKey?
    public let fnLabel: String?
    public let modifier: ModifierKey?
    public let layerTarget: CompactKeyboardLayer?
    public let text: String?
    public let requiresShift: Bool
    public let repeatable: Bool

    public init(
        id: String? = nil,
        label: String,
        shiftLabel: String? = nil,
        symbolName: String? = nil,
        widthWeight: CGFloat = 1.0,
        role: KeyCapRole,
        key: LogicalKey? = nil,
        fnKey: LogicalKey? = nil,
        fnLabel: String? = nil,
        modifier: ModifierKey? = nil,
        layerTarget: CompactKeyboardLayer? = nil,
        text: String? = nil,
        requiresShift: Bool = false,
        repeatable: Bool = false
    ) {
        self.id = id ?? "\(role)-\(label)-\(symbolName ?? "")-\(widthWeight)"
        self.label = label
        self.shiftLabel = shiftLabel
        self.symbolName = symbolName
        self.widthWeight = widthWeight
        self.role = role
        self.key = key
        self.fnKey = fnKey
        self.fnLabel = fnLabel
        self.modifier = modifier
        self.layerTarget = layerTarget
        self.text = text
        self.requiresShift = requiresShift
        self.repeatable = repeatable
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
        fnKey: LogicalKey? = nil,
        fnLabel: String? = nil
    ) -> KeyCap {
        let primary = label ?? String(char).uppercased()
        return KeyCap(
            id: "char-\(char)",
            label: primary,
            shiftLabel: shiftLabel,
            widthWeight: widthWeight,
            role: .character,
            key: LogicalKey(character: char),
            fnKey: fnKey,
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
        key: LogicalKey
    ) -> KeyCap {
        KeyCap(
            id: id ?? "mod-\(key)",
            label: label,
            symbolName: symbolName,
            widthWeight: widthWeight,
            role: .modifier,
            key: key,
            modifier: ModifierKey(logicalKey: key),
            repeatable: false
        )
    }

    public static func special(
        id: String? = nil,
        label: String,
        symbolName: String? = nil,
        widthWeight: CGFloat = 1.0,
        key: LogicalKey,
        fnKey: LogicalKey? = nil,
        fnLabel: String? = nil,
        role: KeyCapRole = .action,
        repeatable: Bool = false
    ) -> KeyCap {
        KeyCap(
            id: id ?? "spec-\(key)-\(label)",
            label: label,
            symbolName: symbolName,
            widthWeight: widthWeight,
            role: role,
            key: key,
            fnKey: fnKey,
            fnLabel: fnLabel,
            repeatable: repeatable
        )
    }

    public static func shiftedCharacter(
        _ display: String,
        baseASCII: Character,
        widthWeight: CGFloat = 1.0
    ) -> KeyCap {
        KeyCap(
            id: "schar-\(display)",
            label: display,
            widthWeight: widthWeight,
            role: .character,
            key: LogicalKey(character: baseASCII),
            text: display,
            requiresShift: true,
            repeatable: true
        )
    }

    public static func layerKey(
        id: String,
        label: String,
        target: CompactKeyboardLayer,
        widthWeight: CGFloat = 1.35
    ) -> KeyCap {
        KeyCap(
            id: id,
            label: label,
            widthWeight: widthWeight,
            role: .layerSwitch,
            layerTarget: target,
            repeatable: false
        )
    }

    public static func symbol(_ text: String) -> KeyCap {
        KeyCap(id: "sym-\(text)", label: text, role: .symbol, text: text, repeatable: true)
    }
}

public struct KeyboardRow: Identifiable, Sendable {
    public let id: String
    public let heightWeight: CGFloat
    public let leadingInsetWeight: CGFloat
    public let trailingInsetWeight: CGFloat
    public let items: [KeyCap]

    public init(
        id: String,
        heightWeight: CGFloat = 1.0,
        leadingInsetWeight: CGFloat = 0.0,
        trailingInsetWeight: CGFloat = 0.0,
        items: [KeyCap]
    ) {
        self.id = id
        self.heightWeight = heightWeight
        self.leadingInsetWeight = leadingInsetWeight
        self.trailingInsetWeight = trailingInsetWeight
        self.items = items
    }
}

/// High-frequency OS shortcut rendered in the top bar and the native iOS keyboard's inputAccessoryView.
public struct KeyboardQuickAction: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let shortcut: RemoteShortcut

    public init(
        id: String? = nil,
        title: String,
        symbolName: String,
        shortcut: RemoteShortcut
    ) {
        self.id = id ?? "\(title)-\(symbolName)"
        self.title = title
        self.symbolName = symbolName
        self.shortcut = shortcut
    }
}
