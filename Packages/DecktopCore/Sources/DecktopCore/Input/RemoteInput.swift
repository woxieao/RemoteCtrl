import Foundation

public enum PointerButton: CaseIterable, Hashable, Sendable {
    case left
    case right
    case middle
}

/// Protocol-agnostic input event. Pointer coordinates are remote desktop pixels.
public enum RemoteInput: Hashable, Sendable {
    case pointerMove(x: UInt16, y: UInt16)
    case pointerButton(PointerButton, down: Bool, x: UInt16, y: UInt16)
    /// Wheel step in RDP wheel units (120 = one notch). The sign keeps the engines' existing convention:
    /// positive vertical = wheel up; horizontal sign is forwarded unchanged to each protocol.
    case scroll(delta: Int16, horizontal: Bool, x: UInt16, y: UInt16)
    case key(LogicalKey, down: Bool)
    /// Committed text without key semantics (IME output, paste).
    case text(String)
}
