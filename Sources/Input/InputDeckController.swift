import Foundation
import Observation

/// Controls the lower hardware deck's explicit trackpad-lock toggle.
@MainActor
@Observable
public final class InputDeckController {
    /// When true, keeps the lower surface locked in pure laptop trackpad mode (0pt deadzone).
    public private(set) var isTrackpadLocked: Bool = false

    public init() {}

    public func setTrackpadLocked(_ locked: Bool) {
        guard isTrackpadLocked != locked else { return }
        isTrackpadLocked = locked
        HapticFeedback.modeSwitch()
    }

    public func toggleTrackpadLock() {
        setTrackpadLocked(!isTrackpadLocked)
    }
}
