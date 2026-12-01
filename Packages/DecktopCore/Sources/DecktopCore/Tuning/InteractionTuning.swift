import Foundation

/// Single source of truth for modifier, trackpad gesture, display convergence, and reconnect tuning constants.
public enum InteractionTuning {
    public enum Modifier {
        /// Hold duration (seconds) required on the self-drawn deck to mechanically lock a modifier key.
        public static let lockHoldDurationSec: TimeInterval = 0.36
        /// Maximum finger drift (points) allowed while detecting a force-press / contact-area surge on a modifier key.
        public static let forcePressMaxMoveDistance: Double = 10.0
        /// Normalized 3D Touch / Haptic Touch force ratio required to promote a modifier to continuous hold.
        public static let forcePressNormalizedThreshold: Double = 0.65
        /// Earliest elapsed time (seconds) after touch-down for contact-radius surge hold promotion.
        public static let areaSurgeMinElapsedSec: TimeInterval = 0.065
        /// Latest elapsed time (seconds) after touch-down for contact-radius surge hold promotion.
        public static let areaSurgeMaxElapsedSec: TimeInterval = 0.32
        /// Minimum `majorRadius / baselineRadius` ratio for contact-area surge hold promotion.
        public static let areaSurgeMinRadiusRatio: Double = 1.24
        /// Minimum `majorRadius - baselineRadius` delta (points) for contact-area surge hold promotion.
        public static let areaSurgeMinRadiusDelta: Double = 4.0
        /// Floor baseline touch radius (points) clamped on touch-down before computing contact-area surge ratios.
        public static let areaSurgeMinBaselineRadius: Double = 12.0
    }

    public enum Trackpad {
        /// Maximum distance (points) outside a keycap's frame that still resolves to the nearest key slot.
        public static let keyHitSlopRadius: Double = 14.0
        /// Single-finger travel (points) in crisp keyboard mode that cancels pending typing and morphs to cursor glide.
        public static let singleGlideThreshold: Double = 14.0
        /// Two-finger centroid travel (points) in keyboard mode that enters co-directional scrolling.
        public static let twoFingerScrollCentroidThreshold: Double = 10.0
        /// Minimum travel (points) required of each finger for keyboard-mode two-finger scroll disambiguation.
        public static let twoFingerScrollMinPerFinger: Double = 5.5
        /// Maximum inter-finger arrival window (seconds) before two touches in keyboard mode commit as rapid typing.
        public static let twoFingerRolloverWindowSec: TimeInterval = 0.16

        /// Single-finger movement deadzone (points) in locked trackpad mode before cursor panning begins.
        public static let lockedMoveThreshold: Double = 3.0
        /// Single-finger movement threshold (points) on the second tap of a double-tap-and-hold drag.
        public static let doubleTapDragMoveThreshold: Double = 5.0
        /// Stationary single-finger hold duration (seconds) in locked trackpad mode that fires a right-click.
        public static let longPressRightClickSec: TimeInterval = 0.36
        /// Multiplier over `lockedMoveThreshold` defining maximum drift for stationary right-click hold.
        public static let longPressStationaryMultiplier: Double = 2.5

        /// Hold duration (seconds) for a second assist finger during active glide to grab left-button drag.
        public static let assistHoldDragSec: TimeInterval = 0.15
        /// Maximum tap duration (seconds) for a second assist finger during active glide to fire a left-click.
        public static let assistTapMaxDurationSec: TimeInterval = 0.24
        /// Maximum movement (points) for an assist click/hold finger before transitioning to two-finger scroll.
        public static let assistMaxTapMove: Double = 12.0

        /// Minimum span change (points) for two-finger pinch zoom activation.
        public static let twoFingerPinchMinDelta: Double = 24.0
        /// Minimum relative span ratio change for opposing two-finger pinch zoom activation.
        public static let twoFingerPinchMinRatioDelta: Double = 0.14
        /// Floor initial span (points) when normalizing relative two-finger pinch ratios.
        public static let twoFingerPinchMinInitialSpan: Double = 40.0
        /// Minimum active finger span (points) required before computing frame-to-frame local zoom multipliers.
        public static let twoFingerZoomMinActiveSpan: Double = 12.0
        /// Deadband around `1.0` suppressing sub-pixel jitter during local pinch zoom.
        public static let twoFingerZoomRatioDeadband: Double = 0.002
        /// Minimum per-finger movement (points) before evaluating two-finger directional cosine similarity.
        public static let twoFingerMinFingerTravel: Double = 4.0
        /// Upper cosine similarity bound (`< -0.15`) classifying two fingers as moving in opposing directions.
        public static let twoFingerOpposingCosMax: Double = -0.15
        /// Span-delta to centroid-travel ratio for anchored single-thumb pinch zoom detection.
        public static let twoFingerAnchoredSpanVsCentroidRatio: Double = 1.6
        /// Centroid travel (points) in locked trackpad mode to commit co-directional two-finger scroll.
        public static let lockedScrollCentroidThreshold: Double = 7.0
        /// Lower cosine similarity bound (`> 0.30`) classifying two fingers as co-directional scroll.
        public static let lockedScrollCoDirectionalCosMin: Double = 0.30

        /// Vertical centroid travel (points) for three-finger Task View / Show Desktop swipes.
        public static let threeFingerSwipeVerticalThreshold: Double = 36.0
        /// Horizontal centroid travel (points) to open the interactive three-finger window switcher.
        public static let threeFingerSwipeHorizontalThreshold: Double = 34.0
        /// Dominant-axis ratio required for three-finger horizontal vs vertical swipe recognition.
        public static let threeFingerAxisDominanceRatio: Double = 1.35
        /// Horizontal centroid stride (points) per `Alt+Tab` / `Cmd+Tab` step once window switching is active.
        public static let threeFingerWindowStepX: Double = 54.0
        /// Minimum travel (points) required of all three fingers before firing a three-finger swipe.
        public static let threeFingerMinPerFinger: Double = 14.0
        /// Grace window (seconds) after two-finger scroll starts during which a third finger upgrades to 3-finger gesture.
        public static let threeFingerUpgradeWindowSec: TimeInterval = 0.18

        /// Maximum interval (seconds) between first tap release and second touch-down for double-tap-drag.
        public static let doubleTapWindowSec: TimeInterval = 0.28
        /// Maximum distance (points) between first tap and second touch-down for double-tap-drag.
        public static let doubleTapMaxDistance: Double = 32.0
        /// Maximum touch duration (seconds) for 1/2/3-finger trackpad tap clicks.
        public static let tapMaxDurationSec: TimeInterval = 0.26

        /// Stationary hold duration (seconds) in keyboard mode before an unmoved key commits `keyDown`.
        public static let pendingKeyHoldCommitSec: TimeInterval = 0.32
        /// Shorter hold duration (seconds) for edge/navigation/delete/enter keys rarely used as cursor-glide starts.
        public static let fastEdgeKeyHoldCommitSec: TimeInterval = 0.14
        /// Delay (seconds) after immediate `keyDown` before key auto-repeat starts.
        public static let keyRepeatInitialDelaySec: TimeInterval = 0.36
        /// Minimum post-hold delay (seconds) before auto-repeat starts after a stationary hold already elapsed.
        public static let keyRepeatPostHoldDelaySec: TimeInterval = 0.06
        /// Interval (seconds) between subsequent auto-repeat keystrokes.
        public static let keyRepeatIntervalSec: TimeInterval = 0.055

        /// Minimum lift velocity (pt/s) after two-finger scroll to engage smooth inertial coasting.
        public static let scrollMomentumMinSpeed: Double = 140.0
        /// Speed floor (pt/s) below which inertial scroll coasts to a clean stop.
        public static let scrollMomentumStopSpeed: Double = 18.0
        /// Exponential friction decay rate (1/s) for inertial trackpad scrolling.
        public static let scrollMomentumDecayRate: Double = 6.2
        /// Upper clamp (seconds) on frame delta during inertial scroll ticks.
        public static let scrollMomentumMaxTickDt: TimeInterval = 0.05

        /// Base pointer sensitivity multiplier during normal single-finger trackpad movement.
        public static let normalMoveSensitivity: Double = 1.15
        /// Pointer sensitivity multiplier during double-tap-and-hold drag.
        public static let tapHoldDragSensitivity: Double = 1.25

        /// Hold duration (milliseconds) on the top-bar `Alt+Tab` / `Cmd+Tab` pill to enter interactive stepping.
        public static let topBarWindowSwitchHoldMs: Int = 220
        /// Horizontal slide stride (points) per step on the top-bar `Alt+Tab` / `Cmd+Tab` pill.
        public static let topBarWindowSwitchStepX: Double = 36.0

        /// Upper-viewport MacBook-style double-tap-and-hold minimum press duration (seconds).
        public static let viewportTapHoldMinPressSec: TimeInterval = 0.08
        /// Upper-viewport double-tap-and-hold allowable movement (points).
        public static let viewportTapHoldAllowableMovement: Double = 32.0
    }

    public enum Reconcile {
        /// Standard settle debounce (seconds) after viewport geometry or connection updates.
        public static let settleDebounceSec: TimeInterval = 0.34
        /// Fast-path debounce (seconds) once `DISP` channel announces dynamic resize readiness.
        public static let immediateDebounceSec: TimeInterval = 0.06
        /// Minimum interval (seconds) enforced between consecutive `SendMonitorLayout` dispatches.
        public static let minDispatchIntervalSec: TimeInterval = 0.65
        /// Follow-up verification delay (seconds) to confirm the server applied the requested size.
        public static let verificationFollowUpSec: TimeInterval = 1.80
        /// Maximum resize attempts per distinct target resolution before giving up.
        public static let maxRetriesPerTarget: Int = 2
        /// Minimum valid viewport dimension (points) before computing dynamic resolutions.
        public static let minViewportDimension: Double = 40.0
        /// Minimum viewport width/height change (points) treated as a meaningful geometry change.
        public static let viewportChangeDelta: Double = 3.0
        /// Minimum display-scale change treated as a meaningful scale change.
        public static let scaleChangeDelta: Double = 0.05
        /// Pixel tolerance within which actual server dimensions are considered converged to desired target.
        public static let convergenceTolerancePx: Int = 8
        /// Viewport short-edge threshold (points) below which initial session DPI locks to 150% (otherwise 125%).
        public static let compactViewportShortEdgeThreshold: Double = 760.0
        /// Minimum logical short-edge pixels guaranteed before DPI scaling so Windows accepts dynamic resize.
        public static let minLogicalShortEdgePx: Double = 600.0
        /// Maximum physical long-edge pixels clamped during desired resolution calculation.
        public static let maxLongEdgePx: Double = 3072.0
        /// Minimum physical long-edge pixels clamped during desired resolution calculation.
        public static let minLongEdgePx: Double = 1280.0
    }

    public enum Reconnect {
        /// Exponential/stepped retry backoff schedule (seconds) after all candidate endpoints fail once.
        public static let backoffSeconds: [Int] = [1, 2, 4, 8, 12, 15]
        /// Maximum automatic reconnect cycles per session before surfacing a terminal failure.
        public static let maxAttempts: Int = 6
    }
}
