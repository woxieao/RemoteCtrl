import SwiftUI
import UIKit

/// Dual-mode laptop C-deck surface:
/// - Keyboard Mode (`isTrackpadLocked == false`): Always 100% crisp full-brightness 5-row physical keyboard
///   with H1 modifiers, dynamic Shift/Caps keycaps, bottom-right cyan Fn legends, plus seamless quick-glide
///   convenience (sliding >= 14pt or two-finger scrolling temporarily morphs to trackpad and snaps right back
///   to 100% crisp keyboard the instant fingers lift).
/// - Trackpad Mode (`isTrackpadLocked == true`): 100% pure matte laptop glass trackpad with zero deadzone
///   cursor tracking, single-finger tap left-click, double-tap, double-tap-hold drag, two-finger tap right-click,
///   and two-finger natural scroll.
public struct UnifiedLaptopDeckSurface: UIViewRepresentable {
    public let keyboard: KeyboardController
    public let pointer: PointerController
    public let camera: ViewportCamera
    public let enableTrackpadMorph: Bool
    public let isTrackpadLocked: Bool
    public var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    public init(
        keyboard: KeyboardController,
        pointer: PointerController,
        camera: ViewportCamera,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        theme: DeckTheme = DeckTheme.preset(for: .modernDark)
    ) {
        self.keyboard = keyboard
        self.pointer = pointer
        self.camera = camera
        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = isTrackpadLocked
        self.theme = theme
    }

    public func makeUIView(context: Context) -> UnifiedLaptopDeckUIView {
        UnifiedLaptopDeckUIView(
            keyboard: keyboard,
            pointer: pointer,
            camera: camera,
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked,
            theme: theme
        )
    }

    public func updateUIView(_ uiView: UnifiedLaptopDeckUIView, context: Context) {
        uiView.sync(
            osKind: keyboard.activeOS,
            densityMode: keyboard.densityMode,
            compactLayer: keyboard.compactLayer,
            rows: keyboard.currentRows(),
            modifierPhases: keyboard.hardwareModifierPhases,
            fnPhase: keyboard.fnPhase,
            capsLockOn: keyboard.capsLockIndicator,
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked,
            isDragHighlighted: pointer.dragLockEnabled || pointer.isLeftButtonHeld,
            isAnyPhysicalButtonHeld: pointer.isLeftButtonHeld || pointer.isRightButtonHeld,
            theme: theme
        )
    }
}

// MARK: - Unified Multi-Touch Surface Controller View

@MainActor
public final class UnifiedLaptopDeckUIView: UIView {
    private enum SurfacePresentation {
        /// Crisp 100% illuminated physical keyboard (never dimmed).
        case keyboard
        /// Pure matte laptop trackpad with live fingertip halo(s).
        case trackpad
    }

    private enum GestureSession {
        case idle
        case pendingDisambiguation
        case typing
        case trackpadPendingTap
        case trackpadRightClickCommitted
        case trackpadMove
        case trackpadGlideAssistPending
        case trackpadGlideAssistDrag
        case trackpadTapHoldDrag
        case trackpadScroll
        case trackpadLocalZoom
        case trackpadThreeFingerPending
        case trackpadThreeFingerWindowSwitch
        case trackpadThreeFingerCommitted
    }

    private final class SurfaceTouch {
        let id: ObjectIdentifier
        let cap: KeyCap?
        let startPoint: CGPoint
        let startTime: TimeInterval
        var currentPoint: CGPoint
        var lastPoint: CGPoint
        var lastTime: TimeInterval
        var isCommittedKey: Bool = false
        var repeatTask: Task<Void, Never>?

        init(id: ObjectIdentifier, cap: KeyCap?, point: CGPoint, time: TimeInterval) {
            self.id = id
            self.cap = cap
            self.startPoint = point
            self.startTime = time
            self.currentPoint = point
            self.lastPoint = point
            self.lastTime = time
        }

        func cancelRepeat() {
            repeatTask?.cancel()
            repeatTask = nil
        }

        var displacementFromStart: CGPoint {
            CGPoint(x: currentPoint.x - startPoint.x, y: currentPoint.y - startPoint.y)
        }

        var distanceFromStart: CGFloat {
            hypot(currentPoint.x - startPoint.x, currentPoint.y - startPoint.y)
        }
    }

    private final class ModifierTouch {
        let cap: KeyCap
        let startPoint: CGPoint
        let startTime: TimeInterval
        let baselineRadius: CGFloat
        var forceTriggered: Bool = false
        var detentTask: Task<Void, Never>?

        init(cap: KeyCap, point: CGPoint, time: TimeInterval, radius: CGFloat) {
            self.cap = cap
            self.startPoint = point
            self.startTime = time
            self.baselineRadius = max(radius, 12.0)
        }

        func cancel() {
            detentTask?.cancel()
            detentTask = nil
        }
    }

    // Dependencies
    private let keyboard: KeyboardController
    private let pointer: PointerController
    private let camera: ViewportCamera

    // Subviews (120Hz GPU-composited layers)
    private let trackpadPlateView = TrackpadPlateView()
    private let keycapCanvasView = KeycapCanvasView()

    // Configuration & synced state
    private var enableTrackpadMorph: Bool
    private var isTrackpadLocked: Bool
    private var wasPhysicalButtonHeld: Bool = false

    // Presentation & gesture state machine
    private var presentation: SurfacePresentation = .keyboard
    private var session: GestureSession = .idle
    private var surfaceTouches: [ObjectIdentifier: SurfaceTouch] = [:]
    private var modifierTouches: [ObjectIdentifier: ModifierTouch] = [:]

    // Trackpad gesture metrics
    private var smoothedVelocity: CGPoint = .zero
    private var lastScrollCentroid: CGPoint = .zero
    private var initialTwoFingerCentroid: CGPoint = .zero
    private var lastZoomCentroid: CGPoint = .zero
    private var initialPinchSpan: CGFloat = 0
    private var lastPinchSpan: CGFloat = 0
    private var scrollStartUptime: TimeInterval = 0
    private var threeFingerStartCentroid: CGPoint = .zero
    private var threeFingerSwitchLastX: CGFloat = 0
    private var pendingTrackpadMaxTouches: Int = 0
    private var pendingTrackpadStartTime: TimeInterval = 0
    private var lastTrackpadSingleTapTime: TimeInterval = 0
    private var lastTrackpadSingleTapPoint: CGPoint = .zero
    private var isDoubleTapDragCandidate: Bool = false
    private var trackpadLongPressTask: Task<Void, Never>?
    private var primaryTrackpadTouchID: ObjectIdentifier?
    private var assistClickTouchID: ObjectIdentifier?
    private var assistClickStartTime: TimeInterval = 0
    private var assistHoldTask: Task<Void, Never>?

    // Ergonomics constants
    private let singleGlideThreshold: CGFloat = 14.0
    private let twoFingerScrollCentroidThreshold: CGFloat = 10.0
    private let twoFingerScrollMinPerFinger: CGFloat = 5.5
    private let twoFingerRolloverWindowSec: TimeInterval = 0.16
    private let lockedTrackpadMoveThreshold: CGFloat = 3.0
    private let trackpadLongPressRightClickMs: Int = 360
    private let trackpadAssistHoldDragMs: Int = 150
    private let trackpadAssistTapMaxDurationSec: TimeInterval = 0.24
    private let trackpadAssistMaxTapMove: CGFloat = 12.0
    private let twoFingerPinchMinDelta: CGFloat = 24.0
    private let twoFingerPinchMinRatioDelta: CGFloat = 0.14
    private let threeFingerSwipeVerticalThreshold: CGFloat = 36.0
    private let threeFingerSwipeHorizontalThreshold: CGFloat = 34.0
    private let threeFingerWindowStepX: CGFloat = 54.0
    private let threeFingerMinPerFinger: CGFloat = 14.0
    private let doubleTapWindowSec: TimeInterval = 0.28
    private let doubleTapMaxDistance: CGFloat = 32.0
    private let tapMaxDurationSec: TimeInterval = 0.26

    public init(
        keyboard: KeyboardController,
        pointer: PointerController,
        camera: ViewportCamera,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        theme: DeckTheme = DeckTheme.preset(for: .modernDark)
    ) {
        self.keyboard = keyboard
        self.pointer = pointer
        self.camera = camera
        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = enableTrackpadMorph && isTrackpadLocked
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        isOpaque = false
        clipsToBounds = false
        backgroundColor = .clear

        trackpadPlateView.isUserInteractionEnabled = false
        keycapCanvasView.isUserInteractionEnabled = false
        trackpadPlateView.applyTheme(theme)
        keycapCanvasView.applyTheme(theme)
        addSubview(trackpadPlateView)
        addSubview(keycapCanvasView)

        keycapCanvasView.configure(
            osKind: keyboard.activeOS,
            densityMode: keyboard.densityMode,
            compactLayer: keyboard.compactLayer,
            rows: keyboard.currentRows(),
            modifierPhases: keyboard.hardwareModifierPhases,
            fnPhase: keyboard.fnPhase,
            capsLockOn: keyboard.capsLockIndicator
        )

        presentation = self.isTrackpadLocked ? .trackpad : .keyboard
        trackpadPlateView.setShowGestureHint(self.isTrackpadLocked)
        applyPresentationVisuals(presentation)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func layoutSubviews() {
        super.layoutSubviews()
        keycapCanvasView.frame = bounds
        trackpadPlateView.frame = bounds.insetBy(dx: 4, dy: 2)
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            resetEverything()
        }
    }

    public func sync(
        osKind: RemoteKeyboardOS,
        densityMode: KeyboardDensityMode,
        compactLayer: CompactKeyboardLayer,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        isDragHighlighted: Bool,
        isAnyPhysicalButtonHeld: Bool,
        theme: DeckTheme
    ) {
        self.enableTrackpadMorph = enableTrackpadMorph
        let effectiveLock = enableTrackpadMorph && isTrackpadLocked
        let lockChanged = (effectiveLock != self.isTrackpadLocked)
        self.isTrackpadLocked = effectiveLock

        trackpadPlateView.applyTheme(theme)
        keycapCanvasView.applyTheme(theme)
        trackpadPlateView.setDragHighlighted(isDragHighlighted)
        trackpadPlateView.setShowGestureHint(effectiveLock)

        let layoutChanged = keycapCanvasView.sync(
            osKind: osKind,
            densityMode: densityMode,
            compactLayer: compactLayer,
            rows: rows,
            modifierPhases: modifierPhases,
            fnPhase: fnPhase,
            capsLockOn: capsLockOn
        )
        if layoutChanged {
            resetTypingTouchesOnly()
        }

        if !enableTrackpadMorph {
            setPresentation(.keyboard, duration: 0.14, haptic: false)
        } else if lockChanged {
            if effectiveLock {
                abortPendingKeyboardTouches()
                setPresentation(.trackpad, duration: 0.14, haptic: false)
            } else {
                // Cleanly end any in-flight trackpad touches when switching back to keyboard
                finishLockedTrackpadIfNeeded()
                if surfaceTouches.isEmpty && !isAnyPhysicalButtonHeld {
                    setPresentation(.keyboard, duration: 0.14, haptic: false)
                }
            }
        } else if wasPhysicalButtonHeld && !isAnyPhysicalButtonHeld {
            if presentation == .trackpad && !effectiveLock && surfaceTouches.isEmpty {
                setPresentation(.keyboard, duration: 0.14, haptic: false)
            }
        }
        wasPhysicalButtonHeld = isAnyPhysicalButtonHeld
    }

    // MARK: - Clean Two-State Presentation (100% Keyboard <-> 100% Trackpad)

    private func applyPresentationVisuals(_ state: SurfacePresentation) {
        switch state {
        case .keyboard:
            keycapCanvasView.alpha = 1.0
            keycapCanvasView.transform = .identity
            trackpadPlateView.alpha = 0.0
        case .trackpad:
            keycapCanvasView.alpha = 0.0
            keycapCanvasView.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
            trackpadPlateView.alpha = 1.0
        }
    }

    private func setPresentation(_ next: SurfacePresentation, duration: TimeInterval, haptic: Bool) {
        guard presentation != next else { return }
        presentation = next
        if haptic && next == .trackpad {
            HapticFeedback.trackpadMorph()
        }

        if duration <= 0.001 {
            applyPresentationVisuals(next)
        } else {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                self.applyPresentationVisuals(next)
            }
        }

        if next != .trackpad {
            trackpadPlateView.updateTouchPoints([], mode: .normal)
        }
    }

    /// Snaps right back to 100% crisp keyboard when a temporary glide/scroll/drag ends.
    private func finishTemporaryTrackpadGesture() {
        guard !isTrackpadLocked else { return }
        if pointer.isLeftButtonHeld || pointer.isRightButtonHeld {
            return
        }
        setPresentation(.keyboard, duration: 0.14, haptic: false)
    }

    private func cancelTrackpadTimers() {
        trackpadLongPressTask?.cancel()
        trackpadLongPressTask = nil
        assistHoldTask?.cancel()
        assistHoldTask = nil
    }

    private func finishLockedTrackpadIfNeeded() {
        cancelTrackpadTimers()
        if session == .trackpadMove || session == .trackpadGlideAssistPending {
            pointer.endTrackpadPan()
        } else if session == .trackpadGlideAssistDrag {
            pointer.releaseButton(.left)
            pointer.endTrackpadPan()
        } else if session == .trackpadTapHoldDrag {
            pointer.endTapHoldDrag()
        } else if session == .trackpadLocalZoom {
            camera.snapToOverviewIfNearNormal()
        } else if session == .trackpadThreeFingerWindowSwitch {
            keyboard.endTrackpadWindowSwitch()
        }
        pointer.resetScrollAccumulator()
        surfaceTouches.removeAll()
        primaryTrackpadTouchID = nil
        assistClickTouchID = nil
        session = .idle
        isDoubleTapDragCandidate = false
        pendingTrackpadMaxTouches = 0
    }

    // MARK: - Multi-Touch State Machine

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = ProcessInfo.processInfo.systemUptime

        for touch in touches {
            let loc = touch.location(in: self)
            let id = ObjectIdentifier(touch)

            // 1. Explicit Trackpad Mode -> full laptop trackpad (0pt deadzone, tap-click, 2-finger right-click, drag, scroll)
            if enableTrackpadMorph && isTrackpadLocked {
                handleLockedTrackpadTouchBegan(id: id, loc: loc, timestamp: touch.timestamp, uptime: now)
                continue
            }

            // 2. Holding physical L/R button while touching keyboard -> immediate 0pt-deadzone trackpad drag
            if enableTrackpadMorph && (pointer.isLeftButtonHeld || pointer.isRightButtonHeld) {
                abortPendingKeyboardTouches()
                setPresentation(.trackpad, duration: 0.10, haptic: true)
                let st = SurfaceTouch(id: id, cap: nil, point: loc, time: touch.timestamp)
                surfaceTouches[id] = st
                primaryTrackpadTouchID = id
                session = .trackpadMove
                smoothedVelocity = .zero
                pointer.beginTrackpadPan()
                updateTrackpadHalos()
                continue
            }

            // 3. Second finger joins an active quick-glide -> assist click/drag (tap=left click, hold=drag) or co-directional scroll
            if enableTrackpadMorph && session == .trackpadMove {
                let st = SurfaceTouch(id: id, cap: nil, point: loc, time: touch.timestamp)
                surfaceTouches[id] = st
                if surfaceTouches.count == 2 {
                    beginGlideAssistPending(assistID: id, uptime: now)
                }
                updateTrackpadHalos()
                continue
            }

            // 4. Modifier / Fn key -> instant sticky, firm-press area acceleration, or 360ms lock
            let hitCap = keycapCanvasView.cap(at: loc)
            if let cap = hitCap, cap.isModifierOrFn {
                let mod = ModifierTouch(cap: cap, point: loc, time: touch.timestamp, radius: touch.majorRadius)
                modifierTouches[id] = mod
                keycapCanvasView.setKeyPressed(cap.id, pressed: true)
                keyboard.hardwareModifierTouchDown(cap)
                scheduleModifierDetent(for: id, cap: cap)
                syncModifierVisuals()
                continue
            }

            let st = SurfaceTouch(id: id, cap: hitCap, point: loc, time: touch.timestamp)

            // Non-graphical (SSH) or already committed to rapid typing -> instant physical keyDown
            if !enableTrackpadMorph || session == .typing {
                surfaceTouches[id] = st
                if let cap = hitCap {
                    commitKeyDown(for: st, cap: cap)
                }
                session = .typing
                continue
            }

            // Second regular finger lands while first is still pending disambiguation
            if session == .pendingDisambiguation, let first = surfaceTouches.values.first {
                let dt = touch.timestamp - first.startTime
                surfaceTouches[id] = st
                if let cap = hitCap {
                    keycapCanvasView.setKeyPressed(cap.id, pressed: true)
                }

                // Rhythmic two-thumb rollover typing (> 160ms apart) or 3+ fingers -> commit immediately as typing
                if dt > twoFingerRolloverWindowSec || surfaceTouches.count >= 3 {
                    commitAllPendingKeysToTyping()
                }
                continue
            }

            // First regular touch in crisp keyboard mode
            surfaceTouches[id] = st
            session = .pendingDisambiguation
            if let cap = hitCap {
                keycapCanvasView.setKeyPressed(cap.id, pressed: true)
                schedulePendingKeyHoldCommit(for: id, cap: cap)
            }
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let mod = modifierTouches[id] {
                evaluateModifierForcePress(mod: mod, touch: touch)
                continue
            }
            guard let st = surfaceTouches[id] else { continue }
            st.lastPoint = st.currentPoint
            st.lastTime = st.lastTime == 0 ? touch.timestamp : st.lastTime
            st.currentPoint = touch.location(in: self)
        }

        switch session {
        case .pendingDisambiguation:
            evaluateKeyboardDisambiguation(touches: touches)

        case .trackpadPendingTap:
            evaluateLockedTrackpadPendingTap(touches: touches)

        case .trackpadMove, .trackpadTapHoldDrag, .trackpadGlideAssistDrag:
            processSingleFingerTrackpadMove(touches: touches)

        case .trackpadGlideAssistPending:
            evaluateGlideAssistPending(touches: touches)

        case .trackpadScroll:
            processTwoFingerTrackpadScroll()

        case .trackpadLocalZoom:
            processTwoFingerLocalZoom()

        case .trackpadThreeFingerPending:
            evaluateThreeFingerPending()

        case .trackpadThreeFingerWindowSwitch:
            processThreeFingerWindowSwitch()

        case .idle, .typing, .trackpadRightClickCommitted, .trackpadThreeFingerCommitted:
            break
        }

        if presentation == .trackpad {
            updateTrackpadHalos()
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: false)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: true)
    }

    // MARK: - Plan B Convenience Disambiguation (Keyboard Typing vs Quick Glide/Scroll)

    private func evaluateKeyboardDisambiguation(touches: Set<UITouch>) {
        guard enableTrackpadMorph else { return }
        let active = Array(surfaceTouches.values)

        if active.count == 2 {
            let t1 = active[0]
            let t2 = active[1]
            let d1 = t1.displacementFromStart
            let d2 = t2.displacementFromStart
            let centroidNow = midpoint(t1.currentPoint, t2.currentPoint)
            let centroidStart = midpoint(t1.startPoint, t2.startPoint)
            let centroidDist = hypot(centroidNow.x - centroidStart.x, centroidNow.y - centroidStart.y)
            let dot = d1.x * d2.x + d1.y * d2.y

            // Co-directional two-finger drag -> temporary two-finger scroll
            if centroidDist >= twoFingerScrollCentroidThreshold
                && t1.distanceFromStart >= twoFingerScrollMinPerFinger
                && t2.distanceFromStart >= twoFingerScrollMinPerFinger
                && dot > 0
            {
                if !modifierTouches.isEmpty {
                    keyboard.promotePendingModifiersForPointerAction()
                }
                cancelAllPendingKeyVisuals()
                setPresentation(.trackpad, duration: 0.10, haptic: true)
                session = .trackpadScroll
                lastScrollCentroid = centroidNow
                pointer.resetScrollAccumulator()
                return
            }
            return
        }

        if active.count == 1, let st = active.first {
            if st.distanceFromStart >= singleGlideThreshold {
                // Single-finger quick glide -> cancel key cleanly (zero stray letter!) and move cursor
                cancelAllPendingKeyVisuals()
                setPresentation(.trackpad, duration: 0.10, haptic: true)
                primaryTrackpadTouchID = st.id
                session = .trackpadMove
                smoothedVelocity = .zero
                pointer.beginTrackpadPan()
                if let rawTouch = touches.first(where: { ObjectIdentifier($0) == st.id }) {
                    st.lastTime = rawTouch.timestamp
                }
                st.lastPoint = st.currentPoint
            }
        }
    }

    // MARK: - Pure Trackpad Mode Gestures (1/2/3-Finger Laptop Precision Touchpad)

    private func handleLockedTrackpadTouchBegan(id: ObjectIdentifier, loc: CGPoint, timestamp: TimeInterval, uptime: TimeInterval) {
        let st = SurfaceTouch(id: id, cap: nil, point: loc, time: timestamp)
        surfaceTouches[id] = st

        switch session {
        case .idle:
            cancelTrackpadTimers()
            session = .trackpadPendingTap
            primaryTrackpadTouchID = id
            pendingTrackpadMaxTouches = 1
            pendingTrackpadStartTime = uptime
            smoothedVelocity = .zero
            let dtFromTap = uptime - lastTrackpadSingleTapTime
            let distFromTap = hypot(loc.x - lastTrackpadSingleTapPoint.x, loc.y - lastTrackpadSingleTapPoint.y)
            isDoubleTapDragCandidate = (dtFromTap <= doubleTapWindowSec && distFromTap <= doubleTapMaxDistance)
            if !isDoubleTapDragCandidate && !pointer.isLeftButtonHeld && !pointer.isRightButtonHeld {
                scheduleTrackpadLongPressRightClick(for: id)
            }

        case .trackpadPendingTap:
            cancelTrackpadTimers()
            pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, surfaceTouches.count)
            isDoubleTapDragCandidate = false
            if surfaceTouches.count == 2 {
                let pts = surfaceTouches.values.map(\.currentPoint)
                let mid = midpoint(pts[0], pts[1])
                initialTwoFingerCentroid = mid
                lastScrollCentroid = mid
                initialPinchSpan = distance(pts[0], pts[1])
                lastPinchSpan = initialPinchSpan
            } else if surfaceTouches.count >= 3 {
                enterThreeFingerPending()
            }

        case .trackpadMove:
            if surfaceTouches.count == 2 {
                beginGlideAssistPending(assistID: id, uptime: uptime)
            } else if surfaceTouches.count >= 3 {
                cancelTrackpadTimers()
                pointer.endTrackpadPan()
                pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, surfaceTouches.count)
                enterThreeFingerPending()
            }

        case .trackpadScroll:
            // Allow natural slightly-staggered 3rd finger arrival within 180ms to upgrade into 3-finger gesture;
            // ignore accidental 3rd finger graze after active scrolling has already been running.
            if surfaceTouches.count >= 3 && (uptime - scrollStartUptime) <= 0.18 {
                pointer.resetScrollAccumulator()
                pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, surfaceTouches.count)
                enterThreeFingerPending()
            }

        case .trackpadThreeFingerPending:
            pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, surfaceTouches.count)

        default:
            break
        }

        updateTrackpadHalos()
    }

    private func enterThreeFingerPending() {
        session = .trackpadThreeFingerPending
        let pts = surfaceTouches.values.map(\.currentPoint)
        threeFingerStartCentroid = centroid(pts)
        threeFingerSwitchLastX = threeFingerStartCentroid.x
    }

    private func evaluateLockedTrackpadPendingTap(touches: Set<UITouch>) {
        let active = Array(surfaceTouches.values)

        if active.count >= 3 {
            enterThreeFingerPending()
            evaluateThreeFingerPending()
            return
        }

        if active.count == 2 {
            let t1 = active[0]
            let t2 = active[1]
            let d1 = t1.displacementFromStart
            let d2 = t2.displacementFromStart
            let len1 = t1.distanceFromStart
            let len2 = t2.distanceFromStart
            let centroidNow = midpoint(t1.currentPoint, t2.currentPoint)
            let centroidDist = hypot(centroidNow.x - initialTwoFingerCentroid.x, centroidNow.y - initialTwoFingerCentroid.y)
            let spanNow = distance(t1.currentPoint, t2.currentPoint)
            let spanDelta = spanNow - initialPinchSpan
            let spanRatio = abs(spanDelta) / max(initialPinchSpan, 40.0)

            let bothMoved = (len1 >= 4.0 && len2 >= 4.0)
            let cosSim: CGFloat = bothMoved
                ? (d1.x * d2.x + d1.y * d2.y) / max(1e-4, len1 * len2)
                : 0.0

            // Strict direction-vector + ratio disambiguation with single-latch lock until lift:
            // - Opposing/diverging vectors + span change -> Local Viewport Screen Zoom (1x..4x) + live pan
            // - Co-directional vectors -> Pure Two-Finger Scroll (never accidentally flips to zoom mid-scroll)
            let isOpposingPinch = (bothMoved && cosSim < -0.15 && (spanRatio >= twoFingerPinchMinRatioDelta || abs(spanDelta) >= twoFingerPinchMinDelta))
            let isAnchoredPinch = (!bothMoved && abs(spanDelta) >= twoFingerPinchMinDelta && abs(spanDelta) > centroidDist * 1.6)

            if isOpposingPinch || isAnchoredPinch {
                cancelTrackpadTimers()
                session = .trackpadLocalZoom
                lastPinchSpan = spanNow
                lastZoomCentroid = centroidNow
                HapticFeedback.trackpadMorph()
            } else if centroidDist >= 7.0 && bothMoved && cosSim > 0.30 {
                cancelTrackpadTimers()
                session = .trackpadScroll
                scrollStartUptime = ProcessInfo.processInfo.systemUptime
                lastScrollCentroid = centroidNow
                pointer.resetScrollAccumulator()
            }
            return
        }

        if active.count == 1, let st = active.first {
            let threshold: CGFloat = isDoubleTapDragCandidate ? 5.0 : lockedTrackpadMoveThreshold
            if st.distanceFromStart >= threshold {
                cancelTrackpadTimers()
                smoothedVelocity = .zero
                primaryTrackpadTouchID = st.id
                if isDoubleTapDragCandidate {
                    isDoubleTapDragCandidate = false
                    session = .trackpadTapHoldDrag
                    pointer.beginTapHoldDrag()
                } else {
                    session = .trackpadMove
                    pointer.beginTrackpadPan()
                }
                if let rawTouch = touches.first(where: { ObjectIdentifier($0) == st.id }) {
                    st.lastTime = rawTouch.timestamp
                }
                st.lastPoint = st.currentPoint
            }
        }
    }

    private func processTwoFingerLocalZoom() {
        let active = Array(surfaceTouches.values)
        guard active.count >= 2 else { return }
        let spanNow = distance(active[0].currentPoint, active[1].currentPoint)
        let centroidNow = midpoint(active[0].currentPoint, active[1].currentPoint)

        if lastPinchSpan > 12 {
            let ratio = spanNow / max(lastPinchSpan, 12.0)
            if abs(ratio - 1.0) > 0.002 {
                let anchor = CGPoint(
                    x: pointer.remotePosition.x / max(1, camera.desktopSize.width),
                    y: pointer.remotePosition.y / max(1, camera.desktopSize.height)
                )
                camera.applyManualZoom(scaleMultiplier: ratio, anchorNormalized: anchor)
            }
        }
        lastPinchSpan = spanNow

        let panDx = centroidNow.x - lastZoomCentroid.x
        let panDy = centroidNow.y - lastZoomCentroid.y
        lastZoomCentroid = centroidNow
        if (panDx != 0 || panDy != 0), bounds.width > 1, bounds.height > 1 {
            camera.applyManualPan(deltaNormalized: CGPoint(
                x: panDx / bounds.width,
                y: panDy / bounds.height
            ))
        }
    }

    private func evaluateThreeFingerPending() {
        let active = Array(surfaceTouches.values)
        guard active.count >= 3 else { return }

        let nowCentroid = centroid(active.map(\.currentPoint))
        let dx = nowCentroid.x - threeFingerStartCentroid.x
        let dy = nowCentroid.y - threeFingerStartCentroid.y

        // Require all 3 fingers to actually travel so an accidental resting thumb never fires
        let movedCount = active.filter { $0.distanceFromStart >= threeFingerMinPerFinger }.count
        guard movedCount >= 3 else { return }

        if abs(dy) >= threeFingerSwipeVerticalThreshold && abs(dy) > abs(dx) * 1.35 {
            HapticFeedback.modeSwitch()
            if dy < 0 {
                keyboard.triggerTrackpadMissionControl()
            } else {
                keyboard.triggerTrackpadShowDesktop()
            }
            session = .trackpadThreeFingerCommitted
            return
        }

        if abs(dx) >= threeFingerSwipeHorizontalThreshold && abs(dx) > abs(dy) * 1.35 {
            HapticFeedback.modeSwitch()
            keyboard.beginTrackpadWindowSwitch(forward: dx > 0)
            threeFingerSwitchLastX = nowCentroid.x
            session = .trackpadThreeFingerWindowSwitch
        }
    }

    private func processThreeFingerWindowSwitch() {
        let active = Array(surfaceTouches.values)
        guard active.count >= 2 else { return }
        let nowCentroid = centroid(active.map(\.currentPoint))
        var stepDx = nowCentroid.x - threeFingerSwitchLastX
        while abs(stepDx) >= threeFingerWindowStepX {
            let forward = stepDx > 0
            keyboard.stepTrackpadWindowSwitch(forward: forward)
            HapticFeedback.keyTap()
            threeFingerSwitchLastX += forward ? threeFingerWindowStepX : -threeFingerWindowStepX
            stepDx = nowCentroid.x - threeFingerSwitchLastX
        }
    }

    private func scheduleTrackpadLongPressRightClick(for touchID: ObjectIdentifier) {
        trackpadLongPressTask?.cancel()
        trackpadLongPressTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(self?.trackpadLongPressRightClickMs ?? 360))
            guard !Task.isCancelled, let self,
                  self.session == .trackpadPendingTap,
                  self.surfaceTouches.count == 1,
                  self.pendingTrackpadMaxTouches == 1,
                  !self.pointer.isLeftButtonHeld,
                  !self.pointer.isRightButtonHeld,
                  let st = self.surfaceTouches[touchID],
                  st.distanceFromStart <= self.lockedTrackpadMoveThreshold * 2.5 else { return }
            self.session = .trackpadRightClickCommitted
            self.lastTrackpadSingleTapTime = 0
            self.pointer.tapButton(.right)
        }
    }

    private func beginGlideAssistPending(assistID: ObjectIdentifier, uptime: TimeInterval) {
        assistHoldTask?.cancel()
        assistClickTouchID = assistID
        assistClickStartTime = uptime
        session = .trackpadGlideAssistPending
        if surfaceTouches.count == 2 {
            let pts = surfaceTouches.values.map(\.currentPoint)
            let mid = midpoint(pts[0], pts[1])
            initialTwoFingerCentroid = mid
            lastScrollCentroid = mid
            initialPinchSpan = distance(pts[0], pts[1])
            lastPinchSpan = initialPinchSpan
        }
        assistHoldTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(self?.trackpadAssistHoldDragMs ?? 150))
            guard !Task.isCancelled, let self,
                  self.session == .trackpadGlideAssistPending,
                  let assist = self.assistClickTouchID.flatMap({ self.surfaceTouches[$0] }),
                  assist.distanceFromStart <= self.trackpadAssistMaxTapMove else { return }
            self.session = .trackpadGlideAssistDrag
            if !self.pointer.isLeftButtonHeld {
                self.pointer.pressButton(.left, haptic: .dragGrab)
            }
        }
    }

    private func evaluateGlideAssistPending(touches: Set<UITouch>) {
        // Keep moving the cursor smoothly with the primary gliding finger while disambiguating the assist finger
        processSingleFingerTrackpadMove(touches: touches)

        guard let assistID = assistClickTouchID,
              let assist = surfaceTouches[assistID] else { return }
        if assist.distanceFromStart >= trackpadAssistMaxTapMove {
            // Second finger is actively dragging alongside the first -> upgrade cleanly to two-finger scroll
            assistHoldTask?.cancel()
            assistHoldTask = nil
            assistClickTouchID = nil
            pointer.endTrackpadPan()
            let active = Array(surfaceTouches.values)
            if active.count >= 2 {
                lastScrollCentroid = midpoint(active[0].currentPoint, active[1].currentPoint)
            }
            scrollStartUptime = ProcessInfo.processInfo.systemUptime
            pointer.resetScrollAccumulator()
            session = .trackpadScroll
        }
    }

    private func processSingleFingerTrackpadMove(touches: Set<UITouch>) {
        let st: SurfaceTouch?
        if let primaryID = primaryTrackpadTouchID, let found = surfaceTouches[primaryID] {
            st = found
        } else {
            st = surfaceTouches.values.first
            primaryTrackpadTouchID = st?.id
        }
        guard let st else { return }
        let dx = st.currentPoint.x - st.lastPoint.x
        let dy = st.currentPoint.y - st.lastPoint.y
        guard dx != 0 || dy != 0 else { return }

        var dt: CGFloat = 1.0 / 60.0
        if let rawTouch = touches.first(where: { ObjectIdentifier($0) == st.id }) {
            let rawDt = rawTouch.timestamp - st.lastTime
            if rawDt > 0.001 && rawDt < 0.2 {
                dt = CGFloat(rawDt)
            }
            st.lastTime = rawTouch.timestamp
        }

        let instantVel = CGPoint(x: dx / dt, y: dy / dt)
        smoothedVelocity = CGPoint(
            x: smoothedVelocity.x * 0.62 + instantVel.x * 0.38,
            y: smoothedVelocity.y * 0.62 + instantVel.y * 0.38
        )
        let sensitivity: CGFloat = (session == .trackpadTapHoldDrag) ? 1.25 : 1.15
        pointer.moveCursorByTrackpad(
            translation: CGPoint(x: dx, y: dy),
            velocity: smoothedVelocity,
            sensitivity: sensitivity
        )
        st.lastPoint = st.currentPoint
    }

    private func processTwoFingerTrackpadScroll() {
        let active = Array(surfaceTouches.values)
        guard active.count >= 2 else { return }
        let centroid = midpoint(active[0].currentPoint, active[1].currentPoint)
        let delta = CGPoint(x: centroid.x - lastScrollCentroid.x, y: centroid.y - lastScrollCentroid.y)
        lastScrollCentroid = centroid
        if delta.x != 0 || delta.y != 0 {
            pointer.scroll(delta: delta)
        }
    }

    // MARK: - Touch Completion

    private func finishTouches(_ touches: Set<UITouch>, cancelled: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        var modifierDirty = false

        for touch in touches {
            let id = ObjectIdentifier(touch)

            if let mod = modifierTouches.removeValue(forKey: id) {
                mod.cancel()
                let stillHeld = modifierTouches.values.contains { $0.cap.id == mod.cap.id }
                if !stillHeld {
                    keycapCanvasView.setKeyPressed(mod.cap.id, pressed: false)
                    keyboard.hardwareModifierTouchUp(mod.cap)
                }
                modifierDirty = true
                continue
            }

            guard let st = surfaceTouches.removeValue(forKey: id) else { continue }
            st.cancelRepeat()

            switch session {
            case .pendingDisambiguation:
                if let cap = st.cap {
                    keycapCanvasView.setKeyPressed(cap.id, pressed: false)
                    if !cancelled {
                        keyboard.physicalKeyDown(cap)
                        keyboard.physicalKeyUp(cap)
                    }
                }
                if !cancelled && !surfaceTouches.isEmpty {
                    commitAllPendingKeysToTyping()
                } else if surfaceTouches.isEmpty {
                    session = .idle
                }

            case .typing:
                if let cap = st.cap {
                    let stillHeld = surfaceTouches.values.contains { $0.cap?.id == cap.id }
                    if !stillHeld {
                        keycapCanvasView.setKeyPressed(cap.id, pressed: false)
                        if st.isCommittedKey {
                            keyboard.physicalKeyUp(cap)
                        }
                    }
                }
                if surfaceTouches.isEmpty {
                    session = .idle
                }

            case .trackpadPendingTap, .trackpadThreeFingerPending:
                cancelTrackpadTimers()
                if surfaceTouches.isEmpty {
                    let elapsed = now - pendingTrackpadStartTime
                    if !cancelled && elapsed <= tapMaxDurationSec && !pointer.isLeftButtonHeld && !pointer.isRightButtonHeld {
                        if pendingTrackpadMaxTouches >= 3 {
                            pointer.tapButton(.middle)
                            lastTrackpadSingleTapTime = 0
                        } else if pendingTrackpadMaxTouches == 2 {
                            pointer.tapButton(.right)
                            lastTrackpadSingleTapTime = 0
                        } else {
                            pointer.tapButton(.left)
                            let isSecondTap = (now - lastTrackpadSingleTapTime <= doubleTapWindowSec)
                            lastTrackpadSingleTapTime = isSecondTap ? 0 : now
                            lastTrackpadSingleTapPoint = st.startPoint
                        }
                    }
                    isDoubleTapDragCandidate = false
                    pendingTrackpadMaxTouches = 0
                    primaryTrackpadTouchID = nil
                    session = .idle
                }

            case .trackpadRightClickCommitted:
                cancelTrackpadTimers()
                if surfaceTouches.isEmpty {
                    isDoubleTapDragCandidate = false
                    pendingTrackpadMaxTouches = 0
                    primaryTrackpadTouchID = nil
                    session = .idle
                }

            case .trackpadMove:
                if surfaceTouches.isEmpty {
                    pointer.endTrackpadPan()
                    primaryTrackpadTouchID = nil
                    session = .idle
                    finishTemporaryTrackpadGesture()
                }

            case .trackpadGlideAssistPending:
                assistHoldTask?.cancel()
                assistHoldTask = nil
                if id == assistClickTouchID {
                    let elapsed = now - assistClickStartTime
                    assistClickTouchID = nil
                    if !cancelled && elapsed <= trackpadAssistTapMaxDurationSec && st.distanceFromStart <= trackpadAssistMaxTapMove && !pointer.isLeftButtonHeld {
                        pointer.tapButton(.left)
                    }
                    if surfaceTouches.isEmpty {
                        pointer.endTrackpadPan()
                        primaryTrackpadTouchID = nil
                        session = .idle
                        finishTemporaryTrackpadGesture()
                    } else {
                        session = .trackpadMove
                    }
                } else if surfaceTouches.isEmpty {
                    assistClickTouchID = nil
                    pointer.endTrackpadPan()
                    primaryTrackpadTouchID = nil
                    session = .idle
                    finishTemporaryTrackpadGesture()
                } else {
                    // Primary finger lifted while assist finger remains -> promote remaining touch cleanly without stray click
                    primaryTrackpadTouchID = surfaceTouches.keys.first
                    assistClickTouchID = nil
                    session = .trackpadMove
                }

            case .trackpadGlideAssistDrag:
                if id == assistClickTouchID || surfaceTouches.isEmpty {
                    pointer.releaseButton(.left)
                    assistClickTouchID = nil
                    if surfaceTouches.isEmpty {
                        pointer.endTrackpadPan()
                        primaryTrackpadTouchID = nil
                        session = .idle
                        finishTemporaryTrackpadGesture()
                    } else {
                        session = .trackpadMove
                    }
                } else if id == primaryTrackpadTouchID {
                    primaryTrackpadTouchID = surfaceTouches.keys.first
                }

            case .trackpadTapHoldDrag:
                if surfaceTouches.isEmpty {
                    pointer.endTapHoldDrag()
                    isDoubleTapDragCandidate = false
                    session = .idle
                    finishTemporaryTrackpadGesture()
                }

            case .trackpadScroll:
                if surfaceTouches.isEmpty {
                    pointer.resetScrollAccumulator()
                    session = .idle
                    finishTemporaryTrackpadGesture()
                }

            case .trackpadLocalZoom:
                if surfaceTouches.isEmpty {
                    camera.snapToOverviewIfNearNormal()
                    session = .idle
                }

            case .trackpadThreeFingerWindowSwitch:
                if surfaceTouches.isEmpty {
                    keyboard.endTrackpadWindowSwitch()
                    session = .idle
                }

            case .trackpadThreeFingerCommitted:
                if surfaceTouches.isEmpty {
                    session = .idle
                }

            case .idle:
                break
            }
        }

        if modifierDirty {
            syncModifierVisuals()
        }
        if presentation == .trackpad {
            updateTrackpadHalos()
        }
    }

    // MARK: - Typing Helpers & H1 Modifier Detent

    private func commitAllPendingKeysToTyping() {
        session = .typing
        let ordered = surfaceTouches.values.sorted { $0.startTime < $1.startTime }
        for st in ordered where !st.isCommittedKey {
            if let cap = st.cap {
                commitKeyDown(for: st, cap: cap)
            }
        }
    }

    private func commitKeyDown(for st: SurfaceTouch, cap: KeyCap) {
        guard !st.isCommittedKey else { return }
        st.isCommittedKey = true
        st.cancelRepeat()
        keycapCanvasView.setKeyPressed(cap.id, pressed: true)
        keyboard.physicalKeyDown(cap)
        syncModifierVisuals()

        if cap.repeatable {
            let touchID = st.id
            st.repeatTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                while !Task.isCancelled {
                    guard let self, self.surfaceTouches[touchID] != nil else { return }
                    self.keyboard.physicalKeyRepeat(cap)
                    try? await Task.sleep(for: .milliseconds(55))
                }
            }
        }
    }

    private func schedulePendingKeyHoldCommit(for touchID: ObjectIdentifier, cap: KeyCap) {
        guard let st = surfaceTouches[touchID] else { return }
        st.repeatTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, let self,
                  self.session == .pendingDisambiguation,
                  let active = self.surfaceTouches[touchID],
                  active.distanceFromStart < self.singleGlideThreshold else { return }
            self.commitAllPendingKeysToTyping()
        }
    }

    private func evaluateModifierForcePress(mod: ModifierTouch, touch: UITouch) {
        guard !mod.forceTriggered else { return }
        let loc = touch.location(in: self)
        let moveDist = hypot(loc.x - mod.startPoint.x, loc.y - mod.startPoint.y)
        guard moveDist <= 10.0 else { return }

        let elapsed = touch.timestamp - mod.startTime
        let hardwareForceHit = touch.maximumPossibleForce > 0
            && (touch.force / touch.maximumPossibleForce) >= 0.65
        let areaSurgeHit = elapsed >= 0.065
            && elapsed <= 0.32
            && touch.majorRadius > 0
            && (touch.majorRadius / mod.baselineRadius) >= 1.24
            && (touch.majorRadius - mod.baselineRadius) >= 4.0

        guard hardwareForceHit || areaSurgeHit else { return }
        mod.forceTriggered = true
        mod.cancel()
        keyboard.hardwareModifierForcePressTriggered(mod.cap)
        syncModifierVisuals()
        triggerModifierElasticVisualPulse()
    }

    private func triggerModifierElasticVisualPulse() {
        guard presentation == .keyboard else { return }
        UIView.animate(
            withDuration: 0.08,
            delay: 0,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
        ) {
            self.keycapCanvasView.transform = CGAffineTransform(scaleX: 0.992, y: 0.992)
        } completion: { _ in
            UIView.animate(
                withDuration: 0.14,
                delay: 0,
                usingSpringWithDamping: 0.62,
                initialSpringVelocity: 0.8,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                if self.presentation == .keyboard {
                    self.keycapCanvasView.transform = .identity
                }
            }
        }
    }

    private func scheduleModifierDetent(for touchID: ObjectIdentifier, cap: KeyCap) {
        guard let mod = modifierTouches[touchID] else { return }
        mod.detentTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled, let self,
                  let activeMod = self.modifierTouches[touchID],
                  !activeMod.forceTriggered else { return }
            self.keyboard.hardwareModifierLockDetentReached(cap)
            self.syncModifierVisuals()
            self.triggerModifierElasticVisualPulse()
        }
    }

    private func cancelAllPendingKeyVisuals() {
        for st in surfaceTouches.values {
            st.cancelRepeat()
            if let cap = st.cap {
                keycapCanvasView.setKeyPressed(cap.id, pressed: false)
            }
        }
    }

    private func abortPendingKeyboardTouches() {
        for st in surfaceTouches.values {
            st.cancelRepeat()
            if let cap = st.cap {
                keycapCanvasView.setKeyPressed(cap.id, pressed: false)
                if st.isCommittedKey {
                    keyboard.physicalKeyUp(cap)
                }
            }
        }
        surfaceTouches.removeAll()
        session = .idle
    }

    private func resetTypingTouchesOnly() {
        abortPendingKeyboardTouches()
        for mod in modifierTouches.values {
            mod.cancel()
            keycapCanvasView.setKeyPressed(mod.cap.id, pressed: false)
        }
        modifierTouches.removeAll()
        keyboard.releaseAllKeys()
        syncModifierVisuals()
    }

    private func resetEverything() {
        cancelTrackpadTimers()
        if session == .trackpadMove || session == .trackpadGlideAssistPending {
            pointer.endTrackpadPan()
        } else if session == .trackpadGlideAssistDrag {
            pointer.releaseButton(.left)
            pointer.endTrackpadPan()
        } else if session == .trackpadTapHoldDrag {
            pointer.endTapHoldDrag()
        } else if session == .trackpadLocalZoom {
            camera.snapToOverviewIfNearNormal()
        } else if session == .trackpadThreeFingerWindowSwitch {
            keyboard.endTrackpadWindowSwitch()
        }
        primaryTrackpadTouchID = nil
        assistClickTouchID = nil
        pointer.resetScrollAccumulator()
        resetTypingTouchesOnly()
        trackpadPlateView.updateTouchPoints([], mode: .normal)
    }

    private func syncModifierVisuals() {
        keycapCanvasView.updateModifierState(
            modifierPhases: keyboard.hardwareModifierPhases,
            fnPhase: keyboard.fnPhase,
            capsLockOn: keyboard.capsLockIndicator
        )
    }

    private func updateTrackpadHalos() {
        let localPoints = surfaceTouches.values.map { convert($0.currentPoint, to: trackpadPlateView) }
        let haloMode: TrackpadPlateView.HaloMode = switch session {
        case .trackpadScroll: .scroll
        case .trackpadLocalZoom: .pinchZoom
        case .trackpadThreeFingerPending, .trackpadThreeFingerWindowSwitch, .trackpadThreeFingerCommitted: .threeFinger
        default: .normal
        }
        trackpadPlateView.updateTouchPoints(localPoints, mode: haloMode)
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func centroid(_ pts: [CGPoint]) -> CGPoint {
        guard !pts.isEmpty else { return .zero }
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for p in pts {
            sx += p.x
            sy += p.y
        }
        let n = CGFloat(pts.count)
        return CGPoint(x: sx / n, y: sy / n)
    }
}

// MARK: - Matte Precision Laptop Trackpad Visual Plate

@MainActor
private final class TrackpadPlateView: UIView {
    enum HaloMode {
        case normal
        case scroll
        case pinchZoom
        case threeFinger
    }

    private var touchPoints: [CGPoint] = []
    private var haloMode: HaloMode = .normal
    private var isDragHighlighted: Bool = false
    private var showGestureHint: Bool = false
    private var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        clipsToBounds = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func applyTheme(_ next: DeckTheme) {
        guard theme.id != next.id else { return }
        theme = next
        setNeedsDisplay()
    }

    func setDragHighlighted(_ highlighted: Bool) {
        guard isDragHighlighted != highlighted else { return }
        isDragHighlighted = highlighted
        setNeedsDisplay()
    }

    func setShowGestureHint(_ show: Bool) {
        guard showGestureHint != show else { return }
        showGestureHint = show
        setNeedsDisplay()
    }

    func updateTouchPoints(_ points: [CGPoint], mode: HaloMode) {
        self.touchPoints = points
        self.haloMode = mode
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 12, bounds.height > 12 else { return }

        let insetRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = UIBezierPath(roundedRect: insetRect, cornerRadius: 14)

        // Matte precision glass trackpad body
        theme.trackpadPlateFill.uiColor.setFill()
        path.fill()

        // Crisp anodized rim
        (isDragHighlighted ? theme.trackpadBorderDrag.uiColor : theme.trackpadBorderIdle.uiColor).setStroke()
        path.lineWidth = isDragHighlighted ? 1.8 : 1.0
        path.stroke()

        // Subtle center tactile reference dot
        let dotRect = CGRect(x: bounds.midX - 2.5, y: bounds.midY - 2.5, width: 5, height: 5)
        theme.trackpadCenterDot.uiColor.setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        // Unobtrusive bottom gesture cue in pure trackpad mode when idle
        if showGestureHint && touchPoints.isEmpty && bounds.height >= 120 {
            let hint = L10n.t(
                zh: "轻点左键 · 长按右键 · 边滑边点 · 双指滚动/本地缩放 · 三指切窗",
                en: "Tap Left · Hold Right · Slide+Click · 2F Scroll/Zoom · 3F Switch"
            ) as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: theme.trackpadHintText.uiColor
            ]
            let size = hint.size(withAttributes: attrs)
            hint.draw(
                at: CGPoint(x: bounds.midX - size.width * 0.5, y: bounds.maxY - size.height - 10),
                withAttributes: attrs
            )
        }

        // Live fingertip halo(s) while touching
        for pt in touchPoints {
            let haloRadius: CGFloat = (haloMode == .normal) ? 26 : 22
            let haloRect = CGRect(
                x: pt.x - haloRadius,
                y: pt.y - haloRadius,
                width: haloRadius * 2,
                height: haloRadius * 2
            )
            let baseTint: UIColor = switch haloMode {
            case .normal: .white
            case .scroll: .systemCyan
            case .pinchZoom: .systemMint
            case .threeFinger: .systemIndigo
            }
            ctx.saveGState()
            baseTint.withAlphaComponent(haloMode == .normal ? 0.10 : 0.16).setFill()
            UIBezierPath(ovalIn: haloRect).fill()

            baseTint.withAlphaComponent(haloMode == .normal ? 0.26 : 0.42).setStroke()
            let ringPath = UIBezierPath(ovalIn: haloRect.insetBy(dx: 6, dy: 6))
            ringPath.lineWidth = 1.0
            ringPath.stroke()
            ctx.restoreGState()
        }
    }
}

// MARK: - Anodized Hardware Keycap Renderer View

@MainActor
private final class KeycapCanvasView: UIView {
    private struct KeySlot {
        let cap: KeyCap
        let frame: CGRect
    }

    private var currentOS: RemoteKeyboardOS = .windows
    private var densityMode: KeyboardDensityMode = .full65
    private var compactLayer: CompactKeyboardLayer = .alpha
    private var rows: [KeyboardRow] = []
    private var slots: [KeySlot] = []
    private var pressedKeyIDs: Set<String> = []
    private var modifierPhases: [String: HardwareModifierPhase] = [:]
    private var fnPhase: HardwareModifierPhase = .off
    private var capsLockOn: Bool = false

    private var isShiftActive: Bool {
        modifierPhases.contains { key, phase in
            phase.isActive && key.localizedCaseInsensitiveContains("shift")
        }
    }

    private let keyGap: CGFloat = 4.0
    private let rowGap: CGFloat = 4.5
    private let edgeInsetH: CGFloat = 4.0
    private let edgeInsetV: CGFloat = 2.0

    private var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    private var charIdleColor: UIColor { theme.charKeyFill.uiColor }
    private var specialIdleColor: UIColor { theme.specialKeyFill.uiColor }
    private var pressedColor: UIColor { theme.pressedKeyFill.uiColor }
    private var latchedColor: UIColor { theme.keyLatchedFill.uiColor }
    private var holdingColor: UIColor { theme.keyHoldingFill.uiColor }
    private var fnLatchedColor: UIColor { theme.keyFnLatchedFill.uiColor }
    private var fnHoldingColor: UIColor { theme.keyFnHoldingFill.uiColor }
    private var holdingBorderColor: UIColor { theme.keyHoldingBorder.uiColor }
    private var bevelTopColor: UIColor { theme.keyBevelHighlight.uiColor }
    private var borderColor: UIColor { theme.keyBorder.uiColor }

    func applyTheme(_ next: DeckTheme) {
        guard theme.id != next.id else { return }
        theme = next
        setNeedsDisplay()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        clipsToBounds = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(
        osKind: RemoteKeyboardOS,
        densityMode: KeyboardDensityMode,
        compactLayer: CompactKeyboardLayer,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) {
        self.currentOS = osKind
        self.densityMode = densityMode
        self.compactLayer = compactLayer
        self.rows = rows
        self.modifierPhases = modifierPhases
        self.fnPhase = fnPhase
        self.capsLockOn = capsLockOn
        recomputeSlots()
        setNeedsDisplay()
    }

    func sync(
        osKind: RemoteKeyboardOS,
        densityMode: KeyboardDensityMode,
        compactLayer: CompactKeyboardLayer,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) -> Bool {
        var layoutChanged = false
        var needsRedraw = false

        if osKind != currentOS || densityMode != self.densityMode || compactLayer != self.compactLayer {
            currentOS = osKind
            self.densityMode = densityMode
            self.compactLayer = compactLayer
            self.rows = rows
            layoutChanged = true
            needsRedraw = true
        }
        if self.modifierPhases != modifierPhases {
            self.modifierPhases = modifierPhases
            needsRedraw = true
        }
        if self.fnPhase != fnPhase {
            self.fnPhase = fnPhase
            needsRedraw = true
        }
        if self.capsLockOn != capsLockOn {
            self.capsLockOn = capsLockOn
            needsRedraw = true
        }
        if layoutChanged {
            recomputeSlots()
        }
        if needsRedraw {
            setNeedsDisplay()
        }
        return layoutChanged
    }

    func updateModifierState(
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) {
        self.modifierPhases = modifierPhases
        self.fnPhase = fnPhase
        self.capsLockOn = capsLockOn
        setNeedsDisplay()
    }

    func setKeyPressed(_ keyID: String, pressed: Bool) {
        if pressed {
            if pressedKeyIDs.insert(keyID).inserted {
                setNeedsDisplay()
            }
        } else {
            if pressedKeyIDs.remove(keyID) != nil {
                setNeedsDisplay()
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        recomputeSlots()
        setNeedsDisplay()
    }

    func cap(at point: CGPoint) -> KeyCap? {
        if let direct = slots.first(where: { $0.frame.contains(point) }) {
            return direct.cap
        }
        var best: KeySlot?
        var bestDist = CGFloat(14.0)
        for slot in slots {
            let clampedX = min(max(point.x, slot.frame.minX), slot.frame.maxX)
            let clampedY = min(max(point.y, slot.frame.minY), slot.frame.maxY)
            let dist = hypot(point.x - clampedX, point.y - clampedY)
            if dist < bestDist {
                bestDist = dist
                best = slot
            }
        }
        return best?.cap
    }

    private func recomputeSlots() {
        slots.removeAll(keepingCapacity: true)
        guard bounds.width > 20, bounds.height > 20, !rows.isEmpty else { return }

        let activeKeyGap: CGFloat = (densityMode == .compactPhone) ? 6.0 : keyGap
        let activeRowGap: CGFloat = (densityMode == .compactPhone) ? 11.0 : rowGap
        let activeInsetH: CGFloat = (densityMode == .compactPhone) ? 4.0 : edgeInsetH
        let activeInsetV: CGFloat = (densityMode == .compactPhone) ? 5.0 : edgeInsetV

        let usableW = bounds.width - activeInsetH * 2
        let totalRowGap = activeRowGap * CGFloat(max(0, rows.count - 1))
        let usableH = max(1, bounds.height - activeInsetV * 2 - totalRowGap)
        let totalHeightWeight = rows.reduce(CGFloat(0)) { $0 + $1.heightWeight }

        var y = activeInsetV
        for row in rows {
            let rowH = usableH * (row.heightWeight / max(0.01, totalHeightWeight))
            let itemsWeight = row.items.reduce(CGFloat(0)) { $0 + $1.widthWeight }
            let totalWeight = max(0.01, itemsWeight + row.leadingInsetWeight + row.trailingInsetWeight)
            let totalItemGap = activeKeyGap * CGFloat(max(0, row.items.count - 1))
            let availW = max(1, usableW - totalItemGap)

            var x = activeInsetH + availW * (row.leadingInsetWeight / totalWeight)
            for cap in row.items {
                let itemW = availW * (cap.widthWeight / totalWeight)
                slots.append(KeySlot(
                    cap: cap,
                    frame: CGRect(x: x, y: y, width: itemW, height: rowH)
                ))
                x += itemW + activeKeyGap
            }
            y += rowH + activeRowGap
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        if densityMode == .compactPhone {
            drawCompactNativeIOSKeyboard(in: ctx)
            return
        }
        let shiftOn = isShiftActive

        for slot in slots {
            let cap = slot.cap
            let frame = slot.frame
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: HardwareModifierPhase = cap.isModifierOrFn
                ? (cap.role == .fnToggle ? fnPhase : (modifierPhases[cap.id] ?? .off))
                : .off
            let isCharKey = cap.role == .character

            let path = UIBezierPath(roundedRect: frame, cornerRadius: theme.keyCornerRadius)

            let fill: UIColor
            if cap.role == .fnToggle {
                if modPhase == .holding || modPhase == .locked {
                    fill = fnHoldingColor
                } else if modPhase == .latched {
                    fill = fnLatchedColor
                } else if isPressed {
                    fill = pressedColor
                } else {
                    fill = specialIdleColor
                }
            } else if modPhase == .holding || modPhase == .locked {
                fill = holdingColor
            } else if modPhase == .latched {
                fill = latchedColor
            } else if isPressed {
                fill = pressedColor
            } else {
                fill = isCharKey ? charIdleColor : specialIdleColor
            }

            if theme.usesMechanical3DBevel && !isPressed {
                let dropRect = frame.offsetBy(dx: 0.6, dy: 1.4)
                UIColor.black.withAlphaComponent(0.28).setFill()
                UIBezierPath(roundedRect: dropRect, cornerRadius: theme.keyCornerRadius).fill()
            }

            ctx.saveGState()
            fill.setFill()
            path.fill()

            if !isPressed && modPhase == .off {
                ctx.addPath(path.cgPath)
                ctx.clip()
                bevelTopColor.setFill()
                ctx.fill(CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: theme.usesMechanical3DBevel ? 1.5 : 0.75))
                if theme.usesMechanical3DBevel {
                    ctx.fill(CGRect(x: frame.minX, y: frame.minY, width: 1.2, height: frame.height))
                    UIColor.black.withAlphaComponent(0.18).setFill()
                    ctx.fill(CGRect(x: frame.minX, y: frame.maxY - 1.5, width: frame.width, height: 1.5))
                }
            }
            ctx.restoreGState()

            if modPhase == .holding || modPhase == .locked {
                holdingBorderColor.setStroke()
                path.lineWidth = 1.6
            } else {
                borderColor.setStroke()
                path.lineWidth = 0.6
            }
            path.stroke()

            if modPhase == .locked {
                let lockConfig = UIImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
                if let lockImg = UIImage(systemName: "lock.fill", withConfiguration: lockConfig)?
                    .withTintColor(UIColor.white.withAlphaComponent(0.95), renderingMode: .alwaysOriginal)
                {
                    let sz = lockImg.size
                    let lockRect = CGRect(
                        x: frame.maxX - sz.width - 4.0,
                        y: frame.minY + 3.5,
                        width: sz.width,
                        height: sz.height
                    )
                    lockImg.draw(in: lockRect)
                }
            }

            if cap.role == .capsLock {
                let dotRect = CGRect(x: frame.minX + 6, y: frame.minY + 5, width: 4.5, height: 4.5)
                let dotColor = capsLockOn ? UIColor.systemGreen : UIColor.white.withAlphaComponent(0.18)
                dotColor.setFill()
                UIBezierPath(ovalIn: dotRect).fill()
            }

            drawLegend(for: slot, isHighlighted: isPressed || modPhase.isActive, shiftActive: shiftOn)
        }

        // Signature classic ThinkPad red TrackPoint accent nestled at the G / H / B junction
        if theme.showsTrackPointNub,
           let gSlot = slots.first(where: { $0.cap.id == "char-g" }),
           let hSlot = slots.first(where: { $0.cap.id == "char-h" })
        {
            let nubX = (gSlot.frame.maxX + hSlot.frame.minX) * 0.5
            let nubY = gSlot.frame.maxY + rowGap * 0.35
            let r: CGFloat = 5.2
            let nubRect = CGRect(x: nubX - r, y: nubY - r, width: r * 2, height: r * 2)
            ctx.saveGState()
            UIColor.black.withAlphaComponent(0.55).setFill()
            UIBezierPath(ovalIn: nubRect.insetBy(dx: -1.2, dy: -1.2)).fill()
            UIColor(red: 0.89, green: 0.14, blue: 0.10, alpha: 1.0).setFill()
            UIBezierPath(ovalIn: nubRect).fill()
            UIColor.white.withAlphaComponent(0.28).setFill()
            UIBezierPath(ovalIn: CGRect(x: nubX - 2.0, y: nubY - 2.2, width: 2.4, height: 2.4)).fill()
            ctx.restoreGState()
        }
    }

    // MARK: - 1:1 Native iOS iPhone Dark Keyboard Visual Replica

    private func drawCompactNativeIOSKeyboard(in ctx: CGContext) {
        let shiftOn = isShiftActive
        let iosCharFill = UIColor(red: 0.325, green: 0.325, blue: 0.337, alpha: 1.0)
        let iosFuncFill = UIColor(red: 0.195, green: 0.195, blue: 0.205, alpha: 1.0)
        let iosPressedFill = UIColor(red: 0.455, green: 0.455, blue: 0.470, alpha: 1.0)
        let iosShiftActiveFill = UIColor.white
        let iosShadowColor = UIColor.black.withAlphaComponent(0.45)

        var popups: [(slot: KeySlot, text: String)] = []

        for slot in slots {
            let cap = slot.cap
            let frame = slot.frame
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: HardwareModifierPhase = cap.isModifierOrFn ? (modifierPhases[cap.id] ?? .off) : .off
            let isShiftKey = cap.id.localizedCaseInsensitiveContains("shift")
            let isCharKey = (cap.role == .character)

            // Authentic 1pt bottom keycap shadow
            let shadowRect = frame.offsetBy(dx: 0, dy: 1.0)
            iosShadowColor.setFill()
            UIBezierPath(roundedRect: shadowRect, cornerRadius: 5.0).fill()

            let keyPath = UIBezierPath(roundedRect: frame, cornerRadius: 5.0)
            let fill: UIColor
            if isShiftKey && modPhase.isActive {
                fill = iosShiftActiveFill
            } else if modPhase == .holding || modPhase == .locked {
                fill = holdingColor
            } else if modPhase == .latched {
                fill = latchedColor
            } else if isPressed {
                fill = iosPressedFill
            } else if isCharKey {
                fill = iosCharFill
            } else {
                fill = iosFuncFill
            }
            fill.setFill()
            keyPath.fill()

            if modPhase == .locked {
                let lockConfig = UIImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
                let lockTint = isShiftKey ? UIColor.black : UIColor.white
                if let lockImg = UIImage(systemName: "lock.fill", withConfiguration: lockConfig)?
                    .withTintColor(lockTint, renderingMode: .alwaysOriginal)
                {
                    let sz = lockImg.size
                    lockImg.draw(in: CGRect(x: frame.maxX - sz.width - 3.5, y: frame.minY + 3.0, width: sz.width, height: sz.height))
                }
            }

            let legendColor: UIColor = (isShiftKey && modPhase.isActive) ? .black : .white
            if let sym = cap.symbolName {
                let activeSym = (isShiftKey && modPhase.isActive) ? "shift.fill" : sym
                let config = UIImage.SymbolConfiguration(pointSize: 17.5, weight: .regular)
                if let img = UIImage(systemName: activeSym, withConfiguration: config)?
                    .withTintColor(legendColor, renderingMode: .alwaysOriginal)
                {
                    let sz = img.size
                    img.draw(in: CGRect(
                        x: frame.midX - sz.width * 0.5,
                        y: frame.midY - sz.height * 0.5,
                        width: sz.width,
                        height: sz.height
                    ))
                }
            } else if cap.isSingleASCIILetter {
                let uppercase = (shiftOn != capsLockOn)
                let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
                drawCenteredText(display, in: frame, font: .systemFont(ofSize: 22.0, weight: .regular), color: legendColor)
                if isPressed {
                    popups.append((slot, display))
                }
            } else if cap.id == "k-ios-space" {
                drawCenteredText(
                    L10n.t(zh: "空格", en: "space", ja: "スペース", ko: "스페이스"),
                    in: frame,
                    font: .systemFont(ofSize: 15.0, weight: .regular),
                    color: UIColor.white.withAlphaComponent(0.92)
                )
            } else if cap.id == "k-ios-return" {
                drawCenteredText(
                    L10n.t(zh: "换行", en: "return", ja: "改行", ko: "줄바꿈"),
                    in: frame,
                    font: .systemFont(ofSize: 15.0, weight: .regular),
                    color: UIColor.white.withAlphaComponent(0.92)
                )
            } else {
                let fontSize: CGFloat = isCharKey ? 21.0 : 15.0
                drawCenteredText(cap.label, in: frame, font: .systemFont(ofSize: fontSize, weight: .regular), color: legendColor)
                if isPressed && isCharKey && cap.id != "k-ios-space" {
                    popups.append((slot, cap.label))
                }
            }
        }

        // Authentic iOS floating keycap preview bubble above pressed keys
        for popup in popups {
            let f = popup.slot.frame
            let bubbleW = max(f.width + 14, 44)
            let bubbleH = max(f.height + 10, 48)
            let bubbleRect = CGRect(
                x: max(2, min(bounds.width - bubbleW - 2, f.midX - bubbleW * 0.5)),
                y: f.minY - bubbleH - 4,
                width: bubbleW,
                height: bubbleH
            )
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: UIColor.black.withAlphaComponent(0.45).cgColor)
            UIColor(red: 0.42, green: 0.42, blue: 0.44, alpha: 1.0).setFill()
            UIBezierPath(roundedRect: bubbleRect, cornerRadius: 8.0).fill()
            ctx.restoreGState()

            drawCenteredText(popup.text, in: bubbleRect, font: .systemFont(ofSize: 30.0, weight: .regular), color: .white)
        }
    }

    private func legendFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        if theme.usesMonospacedRetroFont {
            return .monospacedSystemFont(ofSize: size, weight: weight)
        }
        return .systemFont(ofSize: size, weight: weight)
    }

    private func drawLegend(for slot: KeySlot, isHighlighted: Bool, shiftActive: Bool) {
        let cap = slot.cap
        let frame = slot.frame
        let primaryColor = isHighlighted ? theme.keyActiveText.uiColor : theme.keyPrimaryText.uiColor
        let shiftSubColor = isHighlighted
            ? theme.keyActiveText.uiColor.withAlphaComponent(0.85)
            : theme.keyShiftSubText.uiColor
        let fnAccentColor = theme.keyFnAccent.uiColor
        let fnSubColor = fnAccentColor.withAlphaComponent(isHighlighted ? 0.85 : 0.58)

        // 1. Active Fn layer: highlight every Fn-mapped key centered in crisp Fn accent
        if fnPhase.isActive, let fnLabel = cap.fnLabel {
            drawCenteredText(
                fnLabel,
                in: frame,
                font: legendFont(size: 12.5, weight: .semibold),
                color: fnAccentColor
            )
            return
        }

        // 2. Fn key itself uses matching Fn accent when idle, crisp active text when active
        if cap.role == .fnToggle {
            let color = fnPhase.isActive ? theme.keyActiveText.uiColor : fnAccentColor
            drawCenteredText(cap.label, in: frame, font: legendFont(size: 12.5, weight: .semibold), color: color)
            return
        }

        // 3. Symbol/icon keys (arrows with bottom-right Fn legend, Tab, Backspace, Return, Shift, Win)
        if let sym = cap.symbolName {
            let hasFnSub = (cap.fnLabel != nil)
            if let fnLabel = cap.fnLabel {
                drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.0, color: fnSubColor)
            }
            let pointSize: CGFloat = (cap.role == .navigation ? 13.0 : 14.5)
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            if let image = UIImage(systemName: sym, withConfiguration: config)?.withTintColor(primaryColor, renderingMode: .alwaysOriginal) {
                let sz = image.size
                let yOffset: CGFloat = hasFnSub ? -3.5 : 0
                let drawRect = CGRect(
                    x: frame.midX - sz.width * 0.5,
                    y: frame.midY - sz.height * 0.5 + yOffset,
                    width: sz.width,
                    height: sz.height
                )
                image.draw(in: drawRect)
                return
            }
        }

        // 4. Dual-character keys (diagonal layout: Shift top-left, main center, Fn bottom-right)
        if let shiftLabel = cap.shiftLabel {
            if shiftActive {
                let dimBaseColor = theme.keyShiftSubText.uiColor.withAlphaComponent(0.45)
                let baseFont = legendFont(size: 9.5, weight: .medium)
                let baseAttrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: dimBaseColor]
                let baseNS = cap.label as NSString
                baseNS.draw(
                    at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                    withAttributes: baseAttrs
                )

                drawCenteredText(
                    shiftLabel,
                    in: frame.offsetBy(dx: 0, dy: 2.0),
                    font: legendFont(size: 16.5, weight: .semibold),
                    color: primaryColor
                )
            } else {
                let shiftFont = legendFont(size: 9.5, weight: .medium)
                let shiftAttrs: [NSAttributedString.Key: Any] = [.font: shiftFont, .foregroundColor: shiftSubColor]
                let shiftNS = shiftLabel as NSString
                shiftNS.draw(
                    at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                    withAttributes: shiftAttrs
                )

                if let fnLabel = cap.fnLabel {
                    drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.5, color: fnSubColor)
                }

                let mainYOffset: CGFloat = (cap.fnLabel != nil) ? 0.0 : 2.5
                drawCenteredText(
                    cap.label,
                    in: frame.offsetBy(dx: 0, dy: mainYOffset),
                    font: legendFont(size: 15.5, weight: .medium),
                    color: primaryColor
                )
            }
            return
        }

        // 5. 26 ASCII letter keys -> dynamic lowercase / uppercase following Shift XOR CapsLock
        if cap.isSingleASCIILetter {
            let uppercase = (shiftActive != capsLockOn)
            let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
            let font = legendFont(size: uppercase ? 16.5 : 16.0, weight: uppercase ? .semibold : .medium)
            drawCenteredText(display, in: frame, font: font, color: primaryColor)
            return
        }

        // 6. Special text keys (Esc with bottom-right `~, Del with bottom-right Ins, Caps, Ctrl, Alt)
        guard !cap.label.isEmpty else { return }
        if let fnLabel = cap.fnLabel {
            drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.5, color: fnSubColor)
            drawCenteredText(
                cap.label,
                in: frame.offsetBy(dx: 0, dy: -3.5),
                font: legendFont(size: 12.0, weight: .semibold),
                color: primaryColor
            )
            return
        }

        let fontSize: CGFloat = (cap.role == .character) ? 16.0 : 12.0
        let weight: UIFont.Weight = (cap.role == .character) ? .medium : .semibold
        drawCenteredText(cap.label, in: frame, font: legendFont(size: fontSize, weight: weight), color: primaryColor)
    }

    private func drawBottomRightSubText(_ text: String, in frame: CGRect, fontSize: CGFloat, color: UIColor) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let origin = CGPoint(
            x: max(frame.minX + 3, frame.maxX - size.width - 4.5),
            y: max(frame.minY + 3, frame.maxY - size.height - 3.0)
        )
        ns.draw(at: origin, withAttributes: attrs)
    }

    private func drawCenteredText(_ text: String, in frame: CGRect, font: UIFont, color: UIColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let origin = CGPoint(
            x: frame.midX - size.width * 0.5,
            y: frame.midY - size.height * 0.5
        )
        ns.draw(at: origin, withAttributes: attrs)
    }
}
