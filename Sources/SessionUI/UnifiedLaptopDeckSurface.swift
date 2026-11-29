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
    public let enableTrackpadMorph: Bool
    public let isTrackpadLocked: Bool

    public init(
        keyboard: KeyboardController,
        pointer: PointerController,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool
    ) {
        self.keyboard = keyboard
        self.pointer = pointer
        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = isTrackpadLocked
    }

    public func makeUIView(context: Context) -> UnifiedLaptopDeckUIView {
        UnifiedLaptopDeckUIView(
            keyboard: keyboard,
            pointer: pointer,
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked
        )
    }

    public func updateUIView(_ uiView: UnifiedLaptopDeckUIView, context: Context) {
        uiView.sync(
            osKind: keyboard.activeOS,
            rows: keyboard.layout.makeRows(),
            modifierPhases: keyboard.hardwareModifierPhases,
            fnPhase: keyboard.fnPhase,
            capsLockOn: keyboard.capsLockIndicator,
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked,
            isDragHighlighted: pointer.dragLockEnabled || pointer.isLeftButtonHeld,
            isAnyPhysicalButtonHeld: pointer.isLeftButtonHeld || pointer.isRightButtonHeld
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
        case trackpadMove
        case trackpadTapHoldDrag
        case trackpadScroll
        case trackpadPinchZoom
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
        var detentTask: Task<Void, Never>?

        init(cap: KeyCap) {
            self.cap = cap
        }

        func cancel() {
            detentTask?.cancel()
            detentTask = nil
        }
    }

    // Dependencies
    private let keyboard: KeyboardController
    private let pointer: PointerController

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

    // Ergonomics constants
    private let singleGlideThreshold: CGFloat = 14.0
    private let twoFingerScrollCentroidThreshold: CGFloat = 10.0
    private let twoFingerScrollMinPerFinger: CGFloat = 5.5
    private let twoFingerRolloverWindowSec: TimeInterval = 0.16
    private let lockedTrackpadMoveThreshold: CGFloat = 3.0
    private let twoFingerPinchMinDelta: CGFloat = 18.0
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
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool
    ) {
        self.keyboard = keyboard
        self.pointer = pointer
        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = enableTrackpadMorph && isTrackpadLocked
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear

        trackpadPlateView.isUserInteractionEnabled = false
        keycapCanvasView.isUserInteractionEnabled = false
        addSubview(trackpadPlateView)
        addSubview(keycapCanvasView)

        keycapCanvasView.configure(
            osKind: keyboard.activeOS,
            rows: keyboard.layout.makeRows(),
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
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        isDragHighlighted: Bool,
        isAnyPhysicalButtonHeld: Bool
    ) {
        self.enableTrackpadMorph = enableTrackpadMorph
        let effectiveLock = enableTrackpadMorph && isTrackpadLocked
        let lockChanged = (effectiveLock != self.isTrackpadLocked)
        self.isTrackpadLocked = effectiveLock

        trackpadPlateView.setDragHighlighted(isDragHighlighted)
        trackpadPlateView.setShowGestureHint(effectiveLock)

        let layoutChanged = keycapCanvasView.sync(
            osKind: osKind,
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

    private func finishLockedTrackpadIfNeeded() {
        if session == .trackpadMove {
            pointer.endTrackpadPan()
        } else if session == .trackpadTapHoldDrag {
            pointer.endTapHoldDrag()
        } else if session == .trackpadPinchZoom {
            keyboard.endTrackpadPinchZoom()
            pointer.resetPinchAccumulator()
        } else if session == .trackpadThreeFingerWindowSwitch {
            keyboard.endTrackpadWindowSwitch()
        }
        pointer.resetScrollAccumulator()
        surfaceTouches.removeAll()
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
                session = .trackpadMove
                smoothedVelocity = .zero
                pointer.beginTrackpadPan()
                updateTrackpadHalos()
                continue
            }

            // 3. Second finger joins an active quick-glide -> seamlessly enter two-finger scroll
            if enableTrackpadMorph && session == .trackpadMove {
                let st = SurfaceTouch(id: id, cap: nil, point: loc, time: touch.timestamp)
                surfaceTouches[id] = st
                if surfaceTouches.count == 2 {
                    pointer.endTrackpadPan()
                    session = .trackpadScroll
                    let pts = surfaceTouches.values.map(\.currentPoint)
                    lastScrollCentroid = midpoint(pts[0], pts[1])
                    pointer.resetScrollAccumulator()
                }
                updateTrackpadHalos()
                continue
            }

            // 4. Modifier / Fn key -> instant H1 sticky/240ms hold
            let hitCap = keycapCanvasView.cap(at: loc)
            if let cap = hitCap, cap.isModifierOrFn {
                let mod = ModifierTouch(cap: cap)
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

        case .trackpadMove, .trackpadTapHoldDrag:
            processSingleFingerTrackpadMove(touches: touches)

        case .trackpadScroll:
            processTwoFingerTrackpadScroll()

        case .trackpadPinchZoom:
            processTwoFingerPinchZoom()

        case .trackpadThreeFingerPending:
            evaluateThreeFingerPending()

        case .trackpadThreeFingerWindowSwitch:
            processThreeFingerWindowSwitch()

        case .idle, .typing, .trackpadThreeFingerCommitted:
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
            session = .trackpadPendingTap
            pendingTrackpadMaxTouches = 1
            pendingTrackpadStartTime = uptime
            smoothedVelocity = .zero
            let dtFromTap = uptime - lastTrackpadSingleTapTime
            let distFromTap = hypot(loc.x - lastTrackpadSingleTapPoint.x, loc.y - lastTrackpadSingleTapPoint.y)
            isDoubleTapDragCandidate = (dtFromTap <= doubleTapWindowSec && distFromTap <= doubleTapMaxDistance)

        case .trackpadPendingTap:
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
                pointer.endTrackpadPan()
                let pts = surfaceTouches.values.map(\.currentPoint)
                let mid = midpoint(pts[0], pts[1])
                initialTwoFingerCentroid = mid
                lastScrollCentroid = mid
                initialPinchSpan = distance(pts[0], pts[1])
                lastPinchSpan = initialPinchSpan
                scrollStartUptime = uptime
                session = .trackpadScroll
                pointer.resetScrollAccumulator()
            } else if surfaceTouches.count >= 3 {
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
            let centroidNow = midpoint(t1.currentPoint, t2.currentPoint)
            let centroidDist = hypot(centroidNow.x - initialTwoFingerCentroid.x, centroidNow.y - initialTwoFingerCentroid.y)
            let spanNow = distance(t1.currentPoint, t2.currentPoint)
            let spanDelta = spanNow - initialPinchSpan

            // Mutually exclusive disambiguation: clear pinch expansion/contraction locks zoom; otherwise scroll
            if abs(spanDelta) >= twoFingerPinchMinDelta && abs(spanDelta) > centroidDist * 1.35 {
                session = .trackpadPinchZoom
                lastPinchSpan = spanNow
                pointer.resetPinchAccumulator()
                keyboard.beginTrackpadPinchZoom()
                HapticFeedback.trackpadMorph()
            } else if centroidDist >= 5.0 {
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
                smoothedVelocity = .zero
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

    private func processTwoFingerPinchZoom() {
        let active = Array(surfaceTouches.values)
        guard active.count >= 2 else { return }
        let spanNow = distance(active[0].currentPoint, active[1].currentPoint)
        let delta = spanNow - lastPinchSpan
        lastPinchSpan = spanNow
        if delta != 0 {
            pointer.sendPinchZoom(spanDelta: delta)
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

    private func processSingleFingerTrackpadMove(touches: Set<UITouch>) {
        guard let st = surfaceTouches.values.first else { return }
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
                if surfaceTouches.isEmpty {
                    let elapsed = now - pendingTrackpadStartTime
                    if !cancelled && elapsed <= tapMaxDurationSec {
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
                    session = .idle
                }

            case .trackpadMove:
                if surfaceTouches.isEmpty {
                    pointer.endTrackpadPan()
                    session = .idle
                    finishTemporaryTrackpadGesture()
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

            case .trackpadPinchZoom:
                if surfaceTouches.isEmpty {
                    keyboard.endTrackpadPinchZoom()
                    pointer.resetPinchAccumulator()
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

    private func scheduleModifierDetent(for touchID: ObjectIdentifier, cap: KeyCap) {
        guard let mod = modifierTouches[touchID] else { return }
        mod.detentTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            guard !Task.isCancelled, let self, self.modifierTouches[touchID] != nil else { return }
            self.keyboard.hardwareModifierLockDetentReached(cap)
            self.syncModifierVisuals()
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
        if session == .trackpadMove {
            pointer.endTrackpadPan()
        } else if session == .trackpadTapHoldDrag {
            pointer.endTapHoldDrag()
        } else if session == .trackpadPinchZoom {
            keyboard.endTrackpadPinchZoom()
            pointer.resetPinchAccumulator()
        } else if session == .trackpadThreeFingerWindowSwitch {
            keyboard.endTrackpadWindowSwitch()
        }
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
        case .trackpadPinchZoom: .pinchZoom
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

    private let plateColor = UIColor(red: 0.090, green: 0.098, blue: 0.120, alpha: 1.0)
    private let borderIdleColor = UIColor.white.withAlphaComponent(0.13)
    private let borderDragColor = UIColor.systemBlue.withAlphaComponent(0.75)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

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
        plateColor.setFill()
        path.fill()

        // Crisp anodized rim
        (isDragHighlighted ? borderDragColor : borderIdleColor).setStroke()
        path.lineWidth = isDragHighlighted ? 1.8 : 1.0
        path.stroke()

        // Subtle center tactile reference dot
        let dotRect = CGRect(x: bounds.midX - 2.5, y: bounds.midY - 2.5, width: 5, height: 5)
        UIColor.white.withAlphaComponent(0.16).setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        // Unobtrusive bottom gesture cue in pure trackpad mode when idle
        if showGestureHint && touchPoints.isEmpty && bounds.height >= 120 {
            let hint = "单指左键 · 双指右键/滚动/缩放 · 三指中键/切窗/桌面" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10.5, weight: .medium),
                .foregroundColor: UIColor.white.withAlphaComponent(0.24)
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

    // Dark anodized laptop keycap palette + color-coded cyan Fn family
    private let charIdleColor = UIColor(red: 0.145, green: 0.153, blue: 0.175, alpha: 1.0)
    private let specialIdleColor = UIColor(red: 0.110, green: 0.118, blue: 0.138, alpha: 1.0)
    private let pressedColor = UIColor(red: 0.255, green: 0.275, blue: 0.330, alpha: 1.0)
    private let latchedColor = UIColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 0.86)
    private let holdingColor = UIColor(red: 0.05, green: 0.56, blue: 1.0, alpha: 1.0)
    private let fnLatchedColor = UIColor(red: 0.12, green: 0.66, blue: 0.84, alpha: 0.88)
    private let fnHoldingColor = UIColor(red: 0.14, green: 0.72, blue: 0.90, alpha: 1.0)
    private let holdingBorderColor = UIColor.white.withAlphaComponent(0.92)
    private let bevelTopColor = UIColor.white.withAlphaComponent(0.11)
    private let borderColor = UIColor.white.withAlphaComponent(0.07)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(
        osKind: RemoteKeyboardOS,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) {
        self.currentOS = osKind
        self.rows = rows
        self.modifierPhases = modifierPhases
        self.fnPhase = fnPhase
        self.capsLockOn = capsLockOn
        recomputeSlots()
        setNeedsDisplay()
    }

    func sync(
        osKind: RemoteKeyboardOS,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) -> Bool {
        var layoutChanged = false
        var needsRedraw = false

        if osKind != currentOS {
            currentOS = osKind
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

        let usableW = bounds.width - edgeInsetH * 2
        let totalRowGap = rowGap * CGFloat(max(0, rows.count - 1))
        let usableH = max(1, bounds.height - edgeInsetV * 2 - totalRowGap)
        let totalHeightWeight = rows.reduce(CGFloat(0)) { $0 + $1.heightWeight }

        var y = edgeInsetV
        for row in rows {
            let rowH = usableH * (row.heightWeight / max(0.01, totalHeightWeight))
            let totalWidthWeight = row.items.reduce(CGFloat(0)) { $0 + $1.widthWeight }
            let totalItemGap = keyGap * CGFloat(max(0, row.items.count - 1))
            let availW = max(1, usableW - totalItemGap)

            var x = edgeInsetH
            for cap in row.items {
                let itemW = availW * (cap.widthWeight / max(0.01, totalWidthWeight))
                slots.append(KeySlot(
                    cap: cap,
                    frame: CGRect(x: x, y: y, width: itemW, height: rowH)
                ))
                x += itemW + keyGap
            }
            y += rowH + rowGap
        }
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let shiftOn = isShiftActive

        for slot in slots {
            let cap = slot.cap
            let frame = slot.frame
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: HardwareModifierPhase = cap.isModifierOrFn
                ? (cap.role == .fnToggle ? fnPhase : (modifierPhases[cap.id] ?? .off))
                : .off
            let isCharKey = cap.role == .character

            let path = UIBezierPath(roundedRect: frame, cornerRadius: 7.0)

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

            ctx.saveGState()
            fill.setFill()
            path.fill()

            if !isPressed && modPhase == .off {
                ctx.addPath(path.cgPath)
                ctx.clip()
                bevelTopColor.setFill()
                ctx.fill(CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 0.75))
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
    }

    private func drawLegend(for slot: KeySlot, isHighlighted: Bool, shiftActive: Bool) {
        let cap = slot.cap
        let frame = slot.frame
        let primaryColor = isHighlighted ? UIColor.white : UIColor.white.withAlphaComponent(0.92)
        let shiftSubColor = UIColor.white.withAlphaComponent(isHighlighted ? 0.85 : 0.42)
        // Color-coded muted cyan-gray linking every Fn sub-legend directly to the cyan Fn key
        let fnSubColor = UIColor.systemCyan.withAlphaComponent(isHighlighted ? 0.82 : 0.50)

        // 1. Active Fn layer: highlight every Fn-mapped key centered in crisp cyan
        if fnPhase.isActive, let fnLabel = cap.fnLabel {
            drawCenteredText(
                fnLabel,
                in: frame,
                font: .systemFont(ofSize: 12.5, weight: .semibold),
                color: UIColor.systemCyan
            )
            return
        }

        // 2. Fn key itself uses matching cyan legend when idle, crisp white when active
        if cap.role == .fnToggle {
            let color = fnPhase.isActive ? UIColor.white : UIColor.systemCyan.withAlphaComponent(0.88)
            drawCenteredText(cap.label, in: frame, font: .systemFont(ofSize: 12.5, weight: .semibold), color: color)
            return
        }

        // 3. Symbol/icon keys (arrows with bottom-right cyan-gray Fn legend, Tab, Backspace, Return, Shift, Win)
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

        // 4. Dual-character keys (diagonal layout: Shift top-left gray, main center white, Fn bottom-right cyan-gray)
        if let shiftLabel = cap.shiftLabel {
            if shiftActive {
                let dimBaseColor = UIColor.white.withAlphaComponent(0.28)
                let baseFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
                let baseAttrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: dimBaseColor]
                let baseNS = cap.label as NSString
                baseNS.draw(
                    at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                    withAttributes: baseAttrs
                )

                drawCenteredText(
                    shiftLabel,
                    in: frame.offsetBy(dx: 0, dy: 2.0),
                    font: .systemFont(ofSize: 16.5, weight: .semibold),
                    color: UIColor.white
                )
            } else {
                let shiftFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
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
                    font: .systemFont(ofSize: 15.5, weight: .medium),
                    color: primaryColor
                )
            }
            return
        }

        // 5. 26 ASCII letter keys -> dynamic lowercase / uppercase following Shift XOR CapsLock
        if cap.isSingleASCIILetter {
            let uppercase = (shiftActive != capsLockOn)
            let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
            let font = UIFont.systemFont(ofSize: uppercase ? 16.5 : 16.0, weight: uppercase ? .semibold : .medium)
            let color = (uppercase || isHighlighted) ? UIColor.white : UIColor.white.withAlphaComponent(0.90)
            drawCenteredText(display, in: frame, font: font, color: color)
            return
        }

        // 6. Special text keys (Esc with bottom-right `~, Del with bottom-right Ins, Caps, Ctrl, Alt)
        guard !cap.label.isEmpty else { return }
        if let fnLabel = cap.fnLabel {
            drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.5, color: fnSubColor)
            drawCenteredText(
                cap.label,
                in: frame.offsetBy(dx: 0, dy: -3.5),
                font: .systemFont(ofSize: 12.0, weight: .semibold),
                color: primaryColor
            )
            return
        }

        let fontSize: CGFloat = (cap.role == .character) ? 16.0 : 12.0
        let weight: UIFont.Weight = (cap.role == .character) ? .medium : .semibold
        drawCenteredText(cap.label, in: frame, font: .systemFont(ofSize: fontSize, weight: weight), color: primaryColor)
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
