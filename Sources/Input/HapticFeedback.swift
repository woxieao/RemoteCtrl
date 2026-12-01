import CoreHaptics
import UIKit

/// Centralized semantic tactile feedback powered by CoreHaptics custom micro-switch waveforms
/// with zero-latency `prepare()` pre-warming and automatic UIKit impact fallbacks.
@MainActor
public enum HapticFeedback {
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let selection = UISelectionFeedbackGenerator()

    private static var hapticEngine: CHHapticEngine?
    private static var engineNeedsStart: Bool = true

    public static func prepareAll() {
        rigid.prepare()
        heavy.prepare()
        soft.prepare()
        light.prepare()
        medium.prepare()
        selection.prepare()
        ensureCoreHapticsReady()
    }

    /// Physical laptop mouse button press (crisp micro-switch feel).
    public static func mouseDown() {
        if !playTransient(intensity: 0.85, sharpness: 0.88) {
            rigid.impactOccurred(intensity: 0.85)
        }
        soft.prepare()
    }

    /// Physical laptop mouse button release (subtle rebound).
    public static func mouseUp() {
        if !playTransient(intensity: 0.45, sharpness: 0.55) {
            soft.impactOccurred(intensity: 0.55)
        }
        rigid.prepare()
    }

    /// Tap-to-click left button (light crisp tick).
    public static func leftClick() {
        if !playTransient(intensity: 0.62, sharpness: 0.80) {
            light.impactOccurred(intensity: 0.65)
        }
        light.prepare()
    }

    /// Right-click confirmation (firm deeper tactile pulse clearly distinct from left-click).
    public static func rightClick() {
        if !playDoubleTransient(
            firstIntensity: 0.92, firstSharpness: 0.72,
            delay: 0.036,
            secondIntensity: 0.56, secondSharpness: 0.45
        ) {
            rigid.impactOccurred(intensity: 0.92)
            heavy.prepare()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(38))
                heavy.impactOccurred(intensity: 0.58)
                rigid.prepare()
            }
        }
    }

    /// Engaging drag (tap-and-hold grab or drag-lock toggle).
    public static func dragGrab() {
        if !playTransient(intensity: 0.88, sharpness: 0.68) {
            medium.impactOccurred(intensity: 0.90)
        }
    }

    /// Subtle tactile tap for toolbar quick-action buttons.
    public static func keyTap() {
        light.impactOccurred(intensity: 0.42)
    }

    // MARK: - Tiered Tactile Feedback for Hardware Keyboard Modifiers

    /// Initial touch on Ctrl / Alt / Win / Shift / Fn / Caps (clean light tap + zero-latency engine warm-up).
    public static func modifierTap() {
        ensureCoreHapticsReady()
        light.impactOccurred(intensity: 0.48)
        rigid.prepare()
    }

    /// Crisp Force-Touch-style micro-switch double-impulse when firm press engages immediate modifier hold.
    public static func modifierForcePress() {
        if !playDoubleTransient(
            firstIntensity: 0.95, firstSharpness: 0.94,
            delay: 0.030,
            secondIntensity: 0.46, secondSharpness: 0.82
        ) {
            rigid.impactOccurred(intensity: 0.92)
        }
        soft.prepare()
    }

    /// Crisp mechanical click-clack detent fired when long-pressing a modifier locks it (360ms).
    public static func modifierLocked() {
        if !playDoubleTransient(
            firstIntensity: 0.98, firstSharpness: 0.90,
            delay: 0.055,
            secondIntensity: 0.70, secondSharpness: 0.55
        ) {
            rigid.impactOccurred(intensity: 0.95)
            heavy.prepare()
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(55))
                heavy.impactOccurred(intensity: 0.65)
                soft.prepare()
            }
        }
    }

    /// Clean spring rebound when tapping a locked modifier to unlock it.
    public static func modifierUnlocked() {
        if !playTransient(intensity: 0.58, sharpness: 0.50) {
            soft.impactOccurred(intensity: 0.62)
        }
    }

    /// Subtle spring rebound when releasing a held modifier.
    public static func modifierHoldReleased() {
        if !playTransient(intensity: 0.42, sharpness: 0.48) {
            soft.impactOccurred(intensity: 0.45)
        }
    }

    /// Subtle confirmation when the unified keyboard surface morphs into precision trackpad mode.
    public static func trackpadMorph() {
        selection.selectionChanged()
    }

    /// Switching console mode, layout density, theme, or pointer strategy.
    public static func modeSwitch() {
        selection.selectionChanged()
    }

    // MARK: - CoreHaptics Engine Management

    private static func ensureCoreHapticsReady() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if hapticEngine == nil {
            do {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                engine.isAutoShutdownEnabled = true
                engine.stoppedHandler = { _ in
                    Task { @MainActor in
                        HapticFeedback.engineNeedsStart = true
                    }
                }
                engine.resetHandler = {
                    Task { @MainActor in
                        HapticFeedback.engineNeedsStart = true
                    }
                }
                hapticEngine = engine
                engineNeedsStart = true
            } catch {
                hapticEngine = nil
                return
            }
        }
        if engineNeedsStart, let engine = hapticEngine {
            do {
                try engine.start()
                engineNeedsStart = false
            } catch {
                engineNeedsStart = true
            }
        }
    }

    private static func playTransient(intensity: Float, sharpness: Float) -> Bool {
        ensureCoreHapticsReady()
        guard let engine = hapticEngine, !engineNeedsStart else { return false }
        let event = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: 0
        )
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            engineNeedsStart = true
            return false
        }
    }

    private static func playDoubleTransient(
        firstIntensity: Float,
        firstSharpness: Float,
        delay: TimeInterval,
        secondIntensity: Float,
        secondSharpness: Float
    ) -> Bool {
        ensureCoreHapticsReady()
        guard let engine = hapticEngine, !engineNeedsStart else { return false }
        let e1 = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: firstIntensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: firstSharpness)
            ],
            relativeTime: 0
        )
        let e2 = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: secondIntensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: secondSharpness)
            ],
            relativeTime: delay
        )
        do {
            let pattern = try CHHapticPattern(events: [e1, e2], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            engineNeedsStart = true
            return false
        }
    }
}
