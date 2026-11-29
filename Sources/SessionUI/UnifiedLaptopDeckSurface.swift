import SwiftUI
import UIKit

/// Unified laptop C-deck surface combining:
/// 1. Full-size 5-row (65%) physical hardware keyboard with H1 modifier ergonomics
///    (single-tap sticky highlight + 240ms rigid-detent continuous hold + dynamic Shift/Caps/Fn legends).
/// 2. Seamless gesture-driven morph into a genuine laptop precision trackpad:
///    - Single-finger glide (> 13pt) hides the keyboard into a matte glass trackpad and moves the cursor.
///    - Two-finger co-directional drag hides the keyboard and performs smooth laptop vertical/horizontal scroll.
///    - Holding the lower physical Left/Right button + touching the surface enters 0pt-deadzone trackpad drag immediately.
///    - While in trackpad style (active + brief post-lift coast window, or locked), supports 0pt-deadzone multi-stroke glide,
///      1-finger tap Left Click, 2-finger tap Right Click, 2-finger scroll, and double-tap-and-hold drag.
///    - Two-thumb fast rollover typing and key auto-repeat are strictly protected against misfires.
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
        case keyboard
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

    // Subviews (GPU-composited cross-fade)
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
    private var returnToKeyboardTask: Task<Void, Never>?

    // Trackpad gesture metrics
    private var smoothedVelocity: CGPoint = .zero
    private var lastScrollCentroid: CGPoint = .zero
    private var pendingTrackpadMaxTouches: Int = 0
    private var pendingTrackpadStartTime: TimeInterval = 0
    private var lastTrackpadSingleTapTime: TimeInterval = 0
    private var lastTrackpadSingleTapPoint: CGPoint = .zero
    private var isDoubleTapDragCandidate: Bool = false

    // Tuning constants
    private let singleGlideThreshold: CGFloat = 13.0
    private let twoFingerScrollCentroidThreshold: CGFloat = 11.0
    private let twoFingerScrollMinPerFinger: CGFloat = 6.0
    private let twoFingerRolloverWindowSec: TimeInterval = 0.16
    private let trackpadZeroDeadzoneThreshold: CGFloat = 3.0
    private let doubleTapWindowSec: TimeInterval = 0.28
    private let doubleTapMaxDistance: CGFloat = 32.0
    private let tapMaxDurationSec: TimeInterval = 0.26
    private let glideReturnDelayMs: Int = 650
    private let tapReturnDelayMs: Int = 360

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

        if self.isTrackpadLocked {
            presentation = .trackpad
            keycapCanvasView.alpha = 0
            trackpadPlateView.alpha = 1
        } else {
            presentation = .keyboard
            keycapCanvasView.alpha = 1
            trackpadPlateView.alpha = 0
        }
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

        if !enableTrackpadMorph && presentation == .trackpad {
            cancelReturnTimer()
            setPresentation(.keyboard, animated: true, haptic: false)
        } else if lockChanged {
            cancelReturnTimer()
            if effectiveLock {
                abortPendingKeyboardTouches()
                setPresentation(.trackpad, animated: true, haptic: false)
            } else if surfaceTouches.isEmpty && !isAnyPhysicalButtonHeld {
                setPresentation(.keyboard, animated: true, haptic: false)
            }
        } else if wasPhysicalButtonHeld && !isAnyPhysicalButtonHeld {
            // Physical L/R button just released: if surface is idle in temporary trackpad mode, return smoothly
            if presentation == .trackpad && !effectiveLock && surfaceTouches.isEmpty {
                scheduleReturnToKeyboard(delayMs: 480)
            }
        }
        wasPhysicalButtonHeld = isAnyPhysicalButtonHeld
    }

    // MARK: - Presentation Morphing (120Hz GPU Cross-Fade)

    private func setPresentation(_ next: SurfacePresentation, animated: Bool, haptic: Bool) {
        guard presentation != next else { return }
        presentation = next
        if haptic && next == .trackpad {
            HapticFeedback.trackpadMorph()
        }

        let duration: TimeInterval = (next == .trackpad) ? 0.13 : 0.20
        let apply = {
            if next == .trackpad {
                self.keycapCanvasView.alpha = 0.0
                self.keycapCanvasView.transform = CGAffineTransform(scaleX: 0.985, y: 0.985)
                self.trackpadPlateView.alpha = 1.0
            } else {
                self.keycapCanvasView.alpha = 1.0
                self.keycapCanvasView.transform = .identity
                self.trackpadPlateView.alpha = 0.0
            }
        }

        if animated {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction],
                animations: apply
            )
        } else {
            apply()
        }

        if next == .keyboard {
            trackpadPlateView.updateTouchPoints([], isScrolling: false)
        }
    }

    private func cancelReturnTimer() {
        returnToKeyboardTask?.cancel()
        returnToKeyboardTask = nil
    }

    private func scheduleReturnToKeyboard(delayMs: Int) {
        cancelReturnTimer()
        guard enableTrackpadMorph, !isTrackpadLocked else { return }
        // Keep trackpad active while user is holding physical L/R button for multi-stroke drag
        if pointer.isLeftButtonHeld || pointer.isRightButtonHeld { return }

        returnToKeyboardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled, let self else { return }
            guard !self.isTrackpadLocked,
                  self.surfaceTouches.isEmpty,
                  !self.pointer.isLeftButtonHeld,
                  !self.pointer.isRightButtonHeld else { return }
            self.setPresentation(.keyboard, animated: true, haptic: false)
        }
    }

    // MARK: - Multi-Touch State Machine

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelReturnTimer()
        let now = ProcessInfo.processInfo.systemUptime

        for touch in touches {
            let loc = touch.location(in: self)
            let id = ObjectIdentifier(touch)

            // 1. Trackpad presentation (locked or active coast window) -> pure laptop precision trackpad
            if enableTrackpadMorph && presentation == .trackpad {
                handleTrackpadTouchBegan(id: id, loc: loc, timestamp: touch.timestamp, uptime: now)
                continue
            }

            // 2. Holding physical L/R button while touching surface -> immediate 0pt-deadzone trackpad drag
            if enableTrackpadMorph && (pointer.isLeftButtonHeld || pointer.isRightButtonHeld) {
                abortPendingKeyboardTouches()
                setPresentation(.trackpad, animated: true, haptic: true)
                let st = SurfaceTouch(id: id, cap: nil, point: loc, time: touch.timestamp)
                surfaceTouches[id] = st
                session = .trackpadMove
                smoothedVelocity = .zero
                pointer.beginTrackpadPan()
                updateTrackpadHalos()
                continue
            }

            // 3. Keyboard presentation -> check modifier key vs regular key / surface touch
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

            // If a second non-modifier finger arrives while first finger is still pending:
            if session == .pendingDisambiguation, let first = surfaceTouches.values.first {
                let dt = touch.timestamp - first.startTime
                surfaceTouches[id] = st
                if let cap = hitCap {
                    keycapCanvasView.setKeyPressed(cap.id, pressed: true)
                }

                // Rhythmic rollover typing (> 160ms apart) or 3+ fingers -> commit immediately as typing
                if dt > twoFingerRolloverWindowSec || surfaceTouches.count >= 3 {
                    commitAllPendingKeysToTyping()
                }
                continue
            }

            // First regular touch in idle keyboard state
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
            evaluateTrackpadPendingTap(touches: touches)

        case .trackpadMove, .trackpadTapHoldDrag:
            processSingleFingerTrackpadMove(touches: touches)

        case .trackpadScroll:
            processTwoFingerTrackpadScroll()

        case .idle, .typing:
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

    // MARK: - Disambiguation: Keyboard Typing vs Laptop Trackpad Morph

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

            // Co-directional two-finger drag -> morph cleanly into laptop two-finger scroll!
            if centroidDist >= twoFingerScrollCentroidThreshold
                && t1.distanceFromStart >= twoFingerScrollMinPerFinger
                && t2.distanceFromStart >= twoFingerScrollMinPerFinger
                && dot > 0
            {
                if !modifierTouches.isEmpty {
                    keyboard.promotePendingModifiersForPointerAction()
                }
                cancelAllPendingKeyVisuals()
                setPresentation(.trackpad, animated: true, haptic: true)
                session = .trackpadScroll
                lastScrollCentroid = centroidNow
                pointer.resetScrollAccumulator()
                return
            }
            return
        }

        if active.count == 1, let st = active.first {
            if st.distanceFromStart >= singleGlideThreshold {
                // Single-finger cursor glide -> cancel key cleanly (zero stray letter!) and morph into trackpad
                cancelAllPendingKeyVisuals()
                setPresentation(.trackpad, animated: true, haptic: true)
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

    // MARK: - Trackpad Gesture Handling (When Surface Is in Laptop Trackpad Mode)

    private func handleTrackpadTouchBegan(id: ObjectIdentifier, loc: CGPoint, timestamp: TimeInterval, uptime: TimeInterval) {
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
                lastScrollCentroid = midpoint(pts[0], pts[1])
            }

        case .trackpadMove:
            // Second finger joined mid-glide -> seamlessly transition to two-finger scroll
            if surfaceTouches.count == 2 {
                pointer.endTrackpadPan()
                session = .trackpadScroll
                let pts = surfaceTouches.values.map(\.currentPoint)
                lastScrollCentroid = midpoint(pts[0], pts[1])
                pointer.resetScrollAccumulator()
            }

        default:
            break
        }

        updateTrackpadHalos()
    }

    private func evaluateTrackpadPendingTap(touches: Set<UITouch>) {
        let active = Array(surfaceTouches.values)

        if active.count >= 2 {
            let t1 = active[0]
            let t2 = active[1]
            let centroidNow = midpoint(t1.currentPoint, t2.currentPoint)
            let centroidStart = midpoint(t1.startPoint, t2.startPoint)
            if hypot(centroidNow.x - centroidStart.x, centroidNow.y - centroidStart.y) >= trackpadZeroDeadzoneThreshold {
                session = .trackpadScroll
                lastScrollCentroid = centroidNow
                pointer.resetScrollAccumulator()
            }
            return
        }

        if active.count == 1, let st = active.first {
            let threshold: CGFloat = isDoubleTapDragCandidate ? 5.0 : trackpadZeroDeadzoneThreshold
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
        // Lock scroll until all fingers lift (prevents residual cursor jump when lifting two fingers slightly staggered)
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

            // Modifier touch release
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

            // Surface touch release
            guard let st = surfaceTouches.removeValue(forKey: id) else { continue }
            st.cancelRepeat()

            switch session {
            case .pendingDisambiguation:
                if let cap = st.cap {
                    keycapCanvasView.setKeyPressed(cap.id, pressed: false)
                    if !cancelled {
                        // Crisp key tap! Emit down + up cleanly
                        keyboard.physicalKeyDown(cap)
                        keyboard.physicalKeyUp(cap)
                    }
                }
                // Fast two-thumb rollover: if another finger is still down, commit it immediately to typing!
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

            case .trackpadPendingTap:
                if surfaceTouches.isEmpty {
                    let elapsed = now - pendingTrackpadStartTime
                    if !cancelled && elapsed <= tapMaxDurationSec {
                        if pendingTrackpadMaxTouches >= 2 {
                            // Two-finger tap -> Laptop Right Click! Keep trackpad open so user can pick menu item
                            pointer.tapButton(.right)
                            lastTrackpadSingleTapTime = 0
                            scheduleReturnToKeyboard(delayMs: glideReturnDelayMs)
                        } else {
                            // Single-finger tap -> Laptop Left Click! Short return window allows double-click or swift typing
                            pointer.tapButton(.left)
                            let isSecondTap = (now - lastTrackpadSingleTapTime <= doubleTapWindowSec)
                            lastTrackpadSingleTapTime = isSecondTap ? 0 : now
                            lastTrackpadSingleTapPoint = st.startPoint
                            scheduleReturnToKeyboard(delayMs: isSecondTap ? 320 : tapReturnDelayMs)
                        }
                    } else {
                        scheduleReturnToKeyboard(delayMs: glideReturnDelayMs)
                    }
                    isDoubleTapDragCandidate = false
                    pendingTrackpadMaxTouches = 0
                    session = .idle
                }

            case .trackpadMove:
                if surfaceTouches.isEmpty {
                    pointer.endTrackpadPan()
                    session = .idle
                    scheduleReturnToKeyboard(delayMs: glideReturnDelayMs)
                }

            case .trackpadTapHoldDrag:
                if surfaceTouches.isEmpty {
                    pointer.endTapHoldDrag()
                    isDoubleTapDragCandidate = false
                    session = .idle
                    scheduleReturnToKeyboard(delayMs: glideReturnDelayMs)
                }

            case .trackpadScroll:
                if surfaceTouches.isEmpty {
                    pointer.resetScrollAccumulator()
                    session = .idle
                    scheduleReturnToKeyboard(delayMs: glideReturnDelayMs)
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
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, let self, self.modifierTouches[touchID] != nil else { return }
            self.keyboard.hardwareModifierHoldDetentReached(cap)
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
        cancelReturnTimer()
        if session == .trackpadMove {
            pointer.endTrackpadPan()
        } else if session == .trackpadTapHoldDrag {
            pointer.endTapHoldDrag()
        }
        pointer.resetScrollAccumulator()
        resetTypingTouchesOnly()
        trackpadPlateView.updateTouchPoints([], isScrolling: false)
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
        trackpadPlateView.updateTouchPoints(localPoints, isScrolling: session == .trackpadScroll)
    }

    private func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
    }
}

// MARK: - Matte Precision Laptop Trackpad Visual Plate

@MainActor
private final class TrackpadPlateView: UIView {
    private var touchPoints: [CGPoint] = []
    private var isScrolling: Bool = false
    private var isDragHighlighted: Bool = false

    private let plateColor = UIColor(red: 0.088, green: 0.094, blue: 0.112, alpha: 1.0)
    private let borderIdleColor = UIColor.white.withAlphaComponent(0.10)
    private let borderDragColor = UIColor.systemBlue.withAlphaComponent(0.68)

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

    func updateTouchPoints(_ points: [CGPoint], isScrolling: Bool) {
        self.touchPoints = points
        self.isScrolling = isScrolling
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 12, bounds.height > 12 else { return }

        let insetRect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = UIBezierPath(roundedRect: insetRect, cornerRadius: 14)

        // Matte glass trackpad body
        plateColor.setFill()
        path.fill()

        // Crisp anodized edge border
        (isDragHighlighted ? borderDragColor : borderIdleColor).setStroke()
        path.lineWidth = isDragHighlighted ? 1.6 : 1.0
        path.stroke()

        // Subtle center tactile reference dot (clean MacBook / laptop trackpad aesthetic)
        let dotRect = CGRect(x: bounds.midX - 2.5, y: bounds.midY - 2.5, width: 5, height: 5)
        UIColor.white.withAlphaComponent(0.10).setFill()
        UIBezierPath(ovalIn: dotRect).fill()

        // Subtle live fingertip halo(s) so user feels immediate trackpad responsiveness
        for pt in touchPoints {
            let haloRadius: CGFloat = isScrolling ? 22 : 26
            let haloRect = CGRect(
                x: pt.x - haloRadius,
                y: pt.y - haloRadius,
                width: haloRadius * 2,
                height: haloRadius * 2
            )
            let haloColor = isScrolling
                ? UIColor.systemCyan.withAlphaComponent(0.14)
                : UIColor.white.withAlphaComponent(0.10)
            ctx.saveGState()
            haloColor.setFill()
            UIBezierPath(ovalIn: haloRect).fill()

            let ringColor = isScrolling
                ? UIColor.systemCyan.withAlphaComponent(0.32)
                : UIColor.white.withAlphaComponent(0.22)
            ringColor.setStroke()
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

    // Dark anodized laptop keycap palette
    private let charIdleColor = UIColor(red: 0.145, green: 0.153, blue: 0.175, alpha: 1.0)
    private let specialIdleColor = UIColor(red: 0.110, green: 0.118, blue: 0.138, alpha: 1.0)
    private let pressedColor = UIColor(red: 0.255, green: 0.275, blue: 0.330, alpha: 1.0)
    private let latchedColor = UIColor(red: 0.04, green: 0.52, blue: 1.0, alpha: 0.86)
    private let holdingColor = UIColor(red: 0.05, green: 0.56, blue: 1.0, alpha: 1.0)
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

    /// Returns true if OS layout changed (signaling caller to flush active touches).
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
            if modPhase == .holding {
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

            if modPhase == .holding {
                holdingBorderColor.setStroke()
                path.lineWidth = 1.6
            } else {
                borderColor.setStroke()
                path.lineWidth = 0.6
            }
            path.stroke()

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
        let secondaryColor = UIColor.white.withAlphaComponent(isHighlighted ? 0.85 : 0.42)
        let fnSubColor = UIColor.white.withAlphaComponent(isHighlighted ? 0.65 : 0.34)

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

        // 2. Symbol/icon keys (arrows, Tab, Backspace, Return, Shift, Win)
        if let sym = cap.symbolName {
            let hasFnSub = (cap.fnLabel != nil)
            if let fnLabel = cap.fnLabel {
                drawTopRightSubText(fnLabel, in: frame, fontSize: 8.0, color: fnSubColor)
            }
            let pointSize: CGFloat = (cap.role == .navigation ? 13.0 : 14.5)
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            if let image = UIImage(systemName: sym, withConfiguration: config)?.withTintColor(primaryColor, renderingMode: .alwaysOriginal) {
                let sz = image.size
                let yOffset: CGFloat = hasFnSub ? 4.5 : 0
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

        // 3. Dual-character keys (1/! .. =/+, [/{, ]/}, \/|, ;/:, '/", ,/<, ./>, //?)
        if let shiftLabel = cap.shiftLabel {
            if shiftActive {
                // Shift active -> flip visual hierarchy: triggered symbol shines bright & centered, base retreats dim top-left
                let dimBaseColor = UIColor.white.withAlphaComponent(0.28)
                let baseFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
                let baseAttrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: dimBaseColor]
                let baseNS = cap.label as NSString
                let baseSize = baseNS.size(withAttributes: baseAttrs)
                baseNS.draw(
                    at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                    withAttributes: baseAttrs
                )

                let activeFont = UIFont.systemFont(ofSize: 16.5, weight: .semibold)
                let activeAttrs: [NSAttributedString.Key: Any] = [.font: activeFont, .foregroundColor: UIColor.white]
                let activeNS = shiftLabel as NSString
                let activeSize = activeNS.size(withAttributes: activeAttrs)
                let activeY = max(frame.minY + baseSize.height + 1, frame.maxY - activeSize.height - 5.0)
                activeNS.draw(
                    at: CGPoint(x: frame.midX - activeSize.width * 0.5 + 1.5, y: activeY),
                    withAttributes: activeAttrs
                )
            } else {
                // Normal state -> Shift symbol top-left (gray), Fn sub-label top-right (subtle gray), base char center-bottom
                let shiftFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
                let shiftAttrs: [NSAttributedString.Key: Any] = [.font: shiftFont, .foregroundColor: secondaryColor]
                let shiftNS = shiftLabel as NSString
                let shiftSize = shiftNS.size(withAttributes: shiftAttrs)
                shiftNS.draw(
                    at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                    withAttributes: shiftAttrs
                )

                if let fnLabel = cap.fnLabel {
                    drawTopRightSubText(fnLabel, in: frame, fontSize: 8.5, color: fnSubColor)
                }

                let mainFont = UIFont.systemFont(ofSize: 15.5, weight: .medium)
                let mainAttrs: [NSAttributedString.Key: Any] = [.font: mainFont, .foregroundColor: primaryColor]
                let mainNS = cap.label as NSString
                let mainSize = mainNS.size(withAttributes: mainAttrs)
                let mainY = max(frame.minY + shiftSize.height + 1, frame.maxY - mainSize.height - 5.0)
                mainNS.draw(
                    at: CGPoint(x: frame.midX - mainSize.width * 0.5 + 1.0, y: mainY),
                    withAttributes: mainAttrs
                )
            }
            return
        }

        // 4. 26 ASCII letter keys -> dynamic lowercase / uppercase following Shift XOR CapsLock
        if cap.isSingleASCIILetter {
            let uppercase = (shiftActive != capsLockOn)
            let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
            let font = UIFont.systemFont(ofSize: uppercase ? 16.5 : 16.0, weight: uppercase ? .semibold : .medium)
            let color = (uppercase || isHighlighted) ? UIColor.white : UIColor.white.withAlphaComponent(0.90)
            drawCenteredText(display, in: frame, font: font, color: color)
            return
        }

        // 5. Special text keys (Esc with `~, Del with Ins, Caps, Ctrl, Alt, Fn)
        guard !cap.label.isEmpty else { return }
        if let fnLabel = cap.fnLabel {
            drawTopRightSubText(fnLabel, in: frame, fontSize: 8.5, color: fnSubColor)
            let shiftedFrame = frame.offsetBy(dx: 0, dy: 4.5)
            drawCenteredText(cap.label, in: shiftedFrame, font: .systemFont(ofSize: 12.0, weight: .semibold), color: primaryColor)
            return
        }

        let fontSize: CGFloat = (cap.role == .character) ? 16.0 : 12.0
        let weight: UIFont.Weight = (cap.role == .character) ? .medium : .semibold
        drawCenteredText(cap.label, in: frame, font: .systemFont(ofSize: fontSize, weight: weight), color: primaryColor)
    }

    private func drawTopRightSubText(_ text: String, in frame: CGRect, fontSize: CGFloat, color: UIColor) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let origin = CGPoint(
            x: max(frame.minX + 3, frame.maxX - size.width - 4.5),
            y: frame.minY + 3.5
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
