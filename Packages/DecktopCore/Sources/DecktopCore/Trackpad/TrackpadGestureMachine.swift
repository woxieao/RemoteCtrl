import Foundation

public enum DeckSurfaceMode: Hashable, Sendable {
    case keyboard
    case trackpad
}

public enum TrackpadHaloStyle: Hashable, Sendable {
    case normal
    case scroll
    case pinchZoom
    case threeFinger
}

public enum ShortcutHapticKind: Hashable, Sendable {
    case modeSwitch
    case step
    case none
}

public struct TouchSample: Hashable, Sendable {
    public let id: Int
    public let x: Double
    public let y: Double
    public let timestamp: TimeInterval
    public let keyID: String?
    public let isKeyRepeatable: Bool
    public let isFastEdgeKey: Bool

    public init(
        id: Int,
        x: Double,
        y: Double,
        timestamp: TimeInterval,
        keyID: String? = nil,
        isKeyRepeatable: Bool = false,
        isFastEdgeKey: Bool = false
    ) {
        self.id = id
        self.x = x
        self.y = y
        self.timestamp = timestamp
        self.keyID = keyID
        self.isKeyRepeatable = isKeyRepeatable
        self.isFastEdgeKey = isFastEdgeKey
    }
}

public enum TrackpadIntent: Hashable, Sendable {
    case setSurfaceMode(DeckSurfaceMode, animated: Bool, haptic: Bool)
    case setKeyVisualPressed(keyID: String, pressed: Bool)

    case keyDown(keyID: String)
    case keyRepeat(keyID: String)
    case keyUp(keyID: String)
    case promoteModifiersForPointer

    case beginPan
    case moveCursor(dx: Double, dy: Double, velocityX: Double, velocityY: Double, sensitivity: Double)
    case endPan
    case beginTapHoldDrag
    case endTapHoldDrag
    case pressButton(PointerButton, dragHaptic: Bool)
    case releaseButton(PointerButton)
    case tapButton(PointerButton)
    case scroll(dx: Double, dy: Double)
    case resetScroll

    case zoomStarted
    case zoomViewport(scaleMultiplier: Double, panDX: Double, panDY: Double)
    case snapViewportOverview

    case performShortcut(RemoteShortcut, haptic: ShortcutHapticKind)
}

/// Pure multi-touch state machine for the dual-mode keyboard + precision laptop trackpad surface.
/// Takes `TouchSample` batches and monotonic `now` timestamps; emits `[TrackpadIntent]` with zero UIKit dependencies.
public struct TrackpadGestureMachine: Sendable {
    private enum Session: Hashable, Sendable {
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

    private struct Point: Hashable, Sendable {
        var x: Double
        var y: Double

        static let zero = Point(x: 0, y: 0)
    }

    private struct TrackedTouch: Sendable {
        let id: Int
        let keyID: String?
        let isKeyRepeatable: Bool
        let startPoint: Point
        let startTime: TimeInterval
        var currentPoint: Point
        var lastPoint: Point
        var lastTime: TimeInterval
        var isCommittedKey: Bool = false
        var pendingHoldCommitTime: TimeInterval?
        var nextRepeatTime: TimeInterval?

        var displacementFromStart: Point {
            Point(x: currentPoint.x - startPoint.x, y: currentPoint.y - startPoint.y)
        }

        var distanceFromStart: Double {
            hypot(currentPoint.x - startPoint.x, currentPoint.y - startPoint.y)
        }
    }

    private typealias T = InteractionTuning.Trackpad

    // Synced configuration
    public private(set) var enableTrackpadMorph: Bool
    public private(set) var isTrackpadLocked: Bool
    public private(set) var isPhysicalButtonHeld: Bool = false
    public var hasActiveModifierTouch: Bool = false
    public private(set) var surfaceMode: DeckSurfaceMode

    // Runtime gesture state
    private var session: Session = .idle
    private var touchOrder: [Int] = []
    private var touches: [Int: TrackedTouch] = [:]

    private var smoothedVelocity: Point = .zero
    private var lastScrollCentroid: Point = .zero
    private var initialTwoFingerCentroid: Point = .zero
    private var lastZoomCentroid: Point = .zero
    private var initialPinchSpan: Double = 0
    private var lastPinchSpan: Double = 0
    private var scrollStartTime: TimeInterval = 0
    private var lastScrollTime: TimeInterval = 0
    private var scrollVelocity: Point = .zero
    private var momentumVelocity: Point = .zero
    private var lastMomentumTickTime: TimeInterval = 0
    private var threeFingerStartCentroid: Point = .zero
    private var threeFingerSwitchLastX: Double = 0
    private var pendingTrackpadMaxTouches: Int = 0
    private var pendingTrackpadStartTime: TimeInterval = 0
    private var lastSingleTapTime: TimeInterval?
    private var lastSingleTapPoint: Point = .zero
    private var isDoubleTapDragCandidate: Bool = false
    private var longPressRightClickDeadline: TimeInterval?
    private var primaryTrackpadTouchID: Int?
    private var assistClickTouchID: Int?
    private var assistClickStartTime: TimeInterval = 0
    private var glideAssistHoldDeadline: TimeInterval?

    public init(enableTrackpadMorph: Bool = true, isTrackpadLocked: Bool = false) {
        let effectiveLock = enableTrackpadMorph && isTrackpadLocked
        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = effectiveLock
        self.surfaceMode = effectiveLock ? .trackpad : .keyboard
    }

    public var haloStyle: TrackpadHaloStyle {
        switch session {
        case .trackpadScroll:
            .scroll
        case .trackpadLocalZoom:
            .pinchZoom
        case .trackpadThreeFingerPending, .trackpadThreeFingerWindowSwitch, .trackpadThreeFingerCommitted:
            .threeFinger
        default:
            .normal
        }
    }

    public var activeTouchLocations: [(x: Double, y: Double)] {
        touchOrder.compactMap { id in
            guard let t = touches[id] else { return nil }
            return (t.currentPoint.x, t.currentPoint.y)
        }
    }

    public var needsPeriodicTick: Bool {
        if longPressRightClickDeadline != nil || glideAssistHoldDeadline != nil || momentumVelocity != .zero {
            return true
        }
        return touches.values.contains {
            $0.pendingHoldCommitTime != nil || $0.nextRepeatTime != nil
        }
    }

    /// Immediately brakes any active inertial scroll coasting (e.g., when a modifier key is pressed).
    public mutating func cancelScrollMomentum() -> [TrackpadIntent] {
        guard momentumVelocity != .zero else { return [] }
        momentumVelocity = .zero
        return [.resetScroll]
    }

    // MARK: - Configuration & Unified Reset

    public mutating func updateConfiguration(
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        isPhysicalButtonHeld: Bool,
        hasActiveModifierTouch: Bool
    ) -> [TrackpadIntent] {
        let effectiveLock = enableTrackpadMorph && isTrackpadLocked
        let lockChanged = (effectiveLock != self.isTrackpadLocked)
        let buttonJustReleased = (self.isPhysicalButtonHeld && !isPhysicalButtonHeld)

        self.enableTrackpadMorph = enableTrackpadMorph
        self.isTrackpadLocked = effectiveLock
        self.isPhysicalButtonHeld = isPhysicalButtonHeld
        self.hasActiveModifierTouch = hasActiveModifierTouch

        var intents: [TrackpadIntent] = []
        if hasActiveModifierTouch || isPhysicalButtonHeld {
            intents += cancelScrollMomentum()
        }
        if !enableTrackpadMorph {
            intents += transitionSurface(to: .keyboard, animated: true, haptic: false)
        } else if lockChanged {
            if effectiveLock {
                intents += abortTypingTouches()
                intents += transitionSurface(to: .trackpad, animated: true, haptic: false)
            } else {
                intents += cancelActiveTrackpadSession()
                if touches.isEmpty && !isPhysicalButtonHeld {
                    intents += transitionSurface(to: .keyboard, animated: true, haptic: false)
                }
            }
        } else if buttonJustReleased {
            if surfaceMode == .trackpad && !effectiveLock && touches.isEmpty {
                intents += transitionSurface(to: .keyboard, animated: true, haptic: false)
            }
        }
        return intents
    }

    /// Single unified teardown path for window removal, layout change, or explicit reset.
    public mutating func cancelAll() -> [TrackpadIntent] {
        var intents = cancelActiveTrackpadSession()
        intents += abortTypingTouches()
        let targetMode: DeckSurfaceMode = (enableTrackpadMorph && isTrackpadLocked) ? .trackpad : .keyboard
        intents += transitionSurface(to: targetMode, animated: false, haptic: false)
        return intents
    }

    // MARK: - Touch Events

    public mutating func began(_ samples: [TouchSample], now: TimeInterval) -> [TrackpadIntent] {
        var intents: [TrackpadIntent] = cancelScrollMomentum()

        for sample in samples {
            let loc = Point(x: sample.x, y: sample.y)

            // 1. Explicit locked trackpad mode
            if enableTrackpadMorph && isTrackpadLocked {
                intents += handleLockedTrackpadTouchBegan(sample: sample, loc: loc, now: now)
                continue
            }

            // 2. Physical L/R button held while touching keyboard -> immediate 0pt-deadzone drag
            if enableTrackpadMorph && isPhysicalButtonHeld {
                intents += abortTypingTouches()
                intents += transitionSurface(to: .trackpad, animated: true, haptic: true)
                insertTouch(TrackedTouch(
                    id: sample.id,
                    keyID: nil,
                    isKeyRepeatable: false,
                    startPoint: loc,
                    startTime: sample.timestamp,
                    currentPoint: loc,
                    lastPoint: loc,
                    lastTime: sample.timestamp
                ))
                primaryTrackpadTouchID = sample.id
                session = .trackpadMove
                smoothedVelocity = .zero
                intents.append(.beginPan)
                continue
            }

            // 3. Second finger joins an active quick-glide -> assist click/drag or co-directional scroll
            if enableTrackpadMorph && session == .trackpadMove {
                insertTouch(TrackedTouch(
                    id: sample.id,
                    keyID: nil,
                    isKeyRepeatable: false,
                    startPoint: loc,
                    startTime: sample.timestamp,
                    currentPoint: loc,
                    lastPoint: loc,
                    lastTime: sample.timestamp
                ))
                if touches.count == 2 {
                    beginGlideAssistPending(assistID: sample.id, now: now)
                }
                continue
            }

            // 4. Non-graphical (SSH) or already committed to rapid typing -> instant physical keyDown
            var tracked = TrackedTouch(
                id: sample.id,
                keyID: sample.keyID,
                isKeyRepeatable: sample.isKeyRepeatable,
                startPoint: loc,
                startTime: sample.timestamp,
                currentPoint: loc,
                lastPoint: loc,
                lastTime: sample.timestamp
            )

            if !enableTrackpadMorph || session == .typing {
                insertTouch(tracked)
                session = .typing
                intents += commitKeyDown(forTouchID: sample.id, now: now)
                continue
            }

            // 5. Second regular finger lands while first is pending disambiguation
            if session == .pendingDisambiguation, let first = orderedTouches.first {
                let dt = sample.timestamp - first.startTime
                insertTouch(tracked)
                if let keyID = sample.keyID {
                    intents.append(.setKeyVisualPressed(keyID: keyID, pressed: true))
                }
                if dt > T.twoFingerRolloverWindowSec || touches.count >= 3 {
                    intents += commitAllPendingKeysToTyping(now: now)
                }
                continue
            }

            // 6. First regular touch in crisp keyboard mode
            if sample.keyID != nil {
                let holdSec = sample.isFastEdgeKey ? T.fastEdgeKeyHoldCommitSec : T.pendingKeyHoldCommitSec
                tracked.pendingHoldCommitTime = now + holdSec
            }
            insertTouch(tracked)
            session = .pendingDisambiguation
            if let keyID = sample.keyID {
                intents.append(.setKeyVisualPressed(keyID: keyID, pressed: true))
            }
        }

        return intents
    }

    public mutating func moved(_ samples: [TouchSample], now: TimeInterval) -> [TrackpadIntent] {
        var movedTimestamps: [Int: TimeInterval] = [:]
        for sample in samples {
            guard var t = touches[sample.id] else { continue }
            t.lastPoint = t.currentPoint
            if t.lastTime == 0 {
                t.lastTime = sample.timestamp
            }
            t.currentPoint = Point(x: sample.x, y: sample.y)
            touches[sample.id] = t
            movedTimestamps[sample.id] = sample.timestamp
        }

        switch session {
        case .pendingDisambiguation:
            return evaluateKeyboardDisambiguation(movedTimestamps: movedTimestamps, now: now)

        case .trackpadPendingTap:
            return evaluateLockedTrackpadPendingTap(movedTimestamps: movedTimestamps, now: now)

        case .trackpadMove, .trackpadTapHoldDrag, .trackpadGlideAssistDrag:
            return processSingleFingerTrackpadMove(movedTimestamps: movedTimestamps)

        case .trackpadGlideAssistPending:
            return evaluateGlideAssistPending(movedTimestamps: movedTimestamps, now: now)

        case .trackpadScroll:
            return processTwoFingerTrackpadScroll(now: now)

        case .trackpadLocalZoom:
            return processTwoFingerLocalZoom()

        case .trackpadThreeFingerPending:
            return evaluateThreeFingerPending()

        case .trackpadThreeFingerWindowSwitch:
            return processThreeFingerWindowSwitch()

        case .idle, .typing, .trackpadRightClickCommitted, .trackpadThreeFingerCommitted:
            return []
        }
    }

    public mutating func ended(_ samples: [TouchSample], now: TimeInterval, cancelled: Bool) -> [TrackpadIntent] {
        var intents: [TrackpadIntent] = []

        for sample in samples {
            guard let removed = removeTouch(id: sample.id) else { continue }

            switch session {
            case .pendingDisambiguation:
                if let keyID = removed.keyID {
                    intents.append(.setKeyVisualPressed(keyID: keyID, pressed: false))
                    if !cancelled {
                        intents.append(.keyDown(keyID: keyID))
                        intents.append(.keyUp(keyID: keyID))
                    }
                }
                if !cancelled && !touches.isEmpty {
                    intents += commitAllPendingKeysToTyping(now: now)
                } else if touches.isEmpty {
                    session = .idle
                }

            case .typing:
                if let keyID = removed.keyID {
                    let stillHeld = touches.values.contains { $0.keyID == keyID }
                    if !stillHeld {
                        intents.append(.setKeyVisualPressed(keyID: keyID, pressed: false))
                        if removed.isCommittedKey {
                            intents.append(.keyUp(keyID: keyID))
                        }
                    }
                }
                if touches.isEmpty {
                    session = .idle
                }

            case .trackpadPendingTap, .trackpadThreeFingerPending:
                clearTrackpadDeadlines()
                if touches.isEmpty {
                    let elapsed = now - pendingTrackpadStartTime
                    if !cancelled && elapsed <= T.tapMaxDurationSec && !isPhysicalButtonHeld {
                        if pendingTrackpadMaxTouches >= 3 {
                            intents.append(.tapButton(.middle))
                            lastSingleTapTime = nil
                        } else if pendingTrackpadMaxTouches == 2 {
                            intents.append(.tapButton(.right))
                            lastSingleTapTime = nil
                        } else {
                            intents.append(.tapButton(.left))
                            let isSecondTap = lastSingleTapTime.map { now - $0 <= T.doubleTapWindowSec } ?? false
                            lastSingleTapTime = isSecondTap ? nil : now
                            lastSingleTapPoint = removed.startPoint
                        }
                    }
                    isDoubleTapDragCandidate = false
                    pendingTrackpadMaxTouches = 0
                    primaryTrackpadTouchID = nil
                    session = .idle
                }

            case .trackpadRightClickCommitted:
                clearTrackpadDeadlines()
                if touches.isEmpty {
                    isDoubleTapDragCandidate = false
                    pendingTrackpadMaxTouches = 0
                    primaryTrackpadTouchID = nil
                    session = .idle
                }

            case .trackpadMove:
                if touches.isEmpty {
                    intents.append(.endPan)
                    primaryTrackpadTouchID = nil
                    session = .idle
                    intents += finishTemporaryTrackpadIfNeeded()
                }

            case .trackpadGlideAssistPending:
                glideAssistHoldDeadline = nil
                if sample.id == assistClickTouchID {
                    let elapsed = now - assistClickStartTime
                    assistClickTouchID = nil
                    if !cancelled
                        && elapsed <= T.assistTapMaxDurationSec
                        && removed.distanceFromStart <= T.assistMaxTapMove
                        && !isPhysicalButtonHeld
                    {
                        intents.append(.tapButton(.left))
                    }
                    if touches.isEmpty {
                        intents.append(.endPan)
                        primaryTrackpadTouchID = nil
                        session = .idle
                        intents += finishTemporaryTrackpadIfNeeded()
                    } else {
                        session = .trackpadMove
                    }
                } else if touches.isEmpty {
                    assistClickTouchID = nil
                    intents.append(.endPan)
                    primaryTrackpadTouchID = nil
                    session = .idle
                    intents += finishTemporaryTrackpadIfNeeded()
                } else {
                    primaryTrackpadTouchID = touchOrder.first
                    assistClickTouchID = nil
                    session = .trackpadMove
                }

            case .trackpadGlideAssistDrag:
                if sample.id == assistClickTouchID || touches.isEmpty {
                    intents.append(.releaseButton(.left))
                    assistClickTouchID = nil
                    if touches.isEmpty {
                        intents.append(.endPan)
                        primaryTrackpadTouchID = nil
                        session = .idle
                        intents += finishTemporaryTrackpadIfNeeded()
                    } else {
                        session = .trackpadMove
                    }
                } else if sample.id == primaryTrackpadTouchID {
                    primaryTrackpadTouchID = touchOrder.first
                }

            case .trackpadTapHoldDrag:
                if touches.isEmpty {
                    intents.append(.endTapHoldDrag)
                    isDoubleTapDragCandidate = false
                    session = .idle
                    intents += finishTemporaryTrackpadIfNeeded()
                }

            case .trackpadScroll:
                if touches.isEmpty {
                    let speed = hypot(scrollVelocity.x, scrollVelocity.y)
                    let recentMove = (now - lastScrollTime) <= 0.12
                    if !cancelled && recentMove && speed >= T.scrollMomentumMinSpeed && !hasActiveModifierTouch && !isPhysicalButtonHeld {
                        momentumVelocity = scrollVelocity
                        lastMomentumTickTime = now
                    } else {
                        intents.append(.resetScroll)
                    }
                    scrollVelocity = .zero
                    session = .idle
                    intents += finishTemporaryTrackpadIfNeeded()
                }

            case .trackpadLocalZoom:
                if touches.isEmpty {
                    intents.append(.snapViewportOverview)
                    session = .idle
                }

            case .trackpadThreeFingerWindowSwitch:
                if touches.isEmpty {
                    intents.append(.performShortcut(.windowSwitchEnd, haptic: .none))
                    session = .idle
                }

            case .trackpadThreeFingerCommitted:
                if touches.isEmpty {
                    session = .idle
                }

            case .idle:
                break
            }
        }

        return intents
    }

    public mutating func tick(now: TimeInterval) -> [TrackpadIntent] {
        var intents: [TrackpadIntent] = []

        if let deadline = longPressRightClickDeadline, now >= deadline - 1e-6 {
            longPressRightClickDeadline = nil
            if session == .trackpadPendingTap,
               touches.count == 1,
               pendingTrackpadMaxTouches == 1,
               !isPhysicalButtonHeld,
               let st = orderedTouches.first,
               st.distanceFromStart <= T.lockedMoveThreshold * T.longPressStationaryMultiplier
            {
                session = .trackpadRightClickCommitted
                lastSingleTapTime = nil
                intents.append(.tapButton(.right))
            }
        }

        if let deadline = glideAssistHoldDeadline, now >= deadline - 1e-6 {
            glideAssistHoldDeadline = nil
            if session == .trackpadGlideAssistPending,
               let assistID = assistClickTouchID,
               let assist = touches[assistID],
               assist.distanceFromStart <= T.assistMaxTapMove
            {
                session = .trackpadGlideAssistDrag
                if !isPhysicalButtonHeld {
                    intents.append(.pressButton(.left, dragHaptic: true))
                }
            }
        }

        if session == .pendingDisambiguation {
            let shouldCommit = orderedTouches.contains { t in
                guard let commitAt = t.pendingHoldCommitTime else { return false }
                return now >= commitAt - 1e-6 && t.distanceFromStart < T.singleGlideThreshold
            }
            if shouldCommit {
                intents += commitAllPendingKeysToTyping(now: now)
            }
        }

        if session == .typing {
            for id in touchOrder {
                guard var t = touches[id],
                      t.isCommittedKey,
                      let repeatAt = t.nextRepeatTime,
                      now >= repeatAt - 1e-6,
                      let keyID = t.keyID else { continue }
                t.nextRepeatTime = now + T.keyRepeatIntervalSec
                touches[id] = t
                intents.append(.keyRepeat(keyID: keyID))
            }
        }

        if momentumVelocity != .zero {
            let dt = min(T.scrollMomentumMaxTickDt, max(0, now - lastMomentumTickTime))
            lastMomentumTickTime = now
            if dt > 0 {
                let decay = exp(-T.scrollMomentumDecayRate * dt)
                let avgVx = momentumVelocity.x * (1.0 + decay) * 0.5
                let avgVy = momentumVelocity.y * (1.0 + decay) * 0.5
                let dx = avgVx * dt
                let dy = avgVy * dt
                momentumVelocity = Point(x: momentumVelocity.x * decay, y: momentumVelocity.y * decay)
                if hypot(momentumVelocity.x, momentumVelocity.y) < T.scrollMomentumStopSpeed {
                    momentumVelocity = .zero
                    intents.append(.resetScroll)
                } else if abs(dx) > 0.01 || abs(dy) > 0.01 {
                    intents.append(.scroll(dx: dx, dy: dy))
                }
            }
        }

        return intents
    }

    // MARK: - Keyboard Quick-Glide / Quick-Scroll Disambiguation

    private mutating func evaluateKeyboardDisambiguation(
        movedTimestamps: [Int: TimeInterval],
        now: TimeInterval
    ) -> [TrackpadIntent] {
        guard enableTrackpadMorph else { return [] }
        let active = orderedTouches
        var intents: [TrackpadIntent] = []

        if active.count == 2 {
            let t1 = active[0]
            let t2 = active[1]
            let d1 = t1.displacementFromStart
            let d2 = t2.displacementFromStart
            let centroidNow = Self.midpoint(t1.currentPoint, t2.currentPoint)
            let centroidStart = Self.midpoint(t1.startPoint, t2.startPoint)
            let centroidDist = hypot(centroidNow.x - centroidStart.x, centroidNow.y - centroidStart.y)
            let dot = d1.x * d2.x + d1.y * d2.y

            if centroidDist >= T.twoFingerScrollCentroidThreshold
                && t1.distanceFromStart >= T.twoFingerScrollMinPerFinger
                && t2.distanceFromStart >= T.twoFingerScrollMinPerFinger
                && dot > 0
            {
                if hasActiveModifierTouch {
                    intents.append(.promoteModifiersForPointer)
                }
                intents += cancelAllPendingKeyVisuals()
                intents += transitionSurface(to: .trackpad, animated: true, haptic: true)
                session = .trackpadScroll
                scrollStartTime = now
                lastScrollTime = now
                scrollVelocity = .zero
                lastScrollCentroid = centroidNow
                intents.append(.resetScroll)
            }
            return intents
        }

        if active.count == 1, var st = active.first, st.distanceFromStart >= T.singleGlideThreshold {
            intents += cancelAllPendingKeyVisuals()
            intents += transitionSurface(to: .trackpad, animated: true, haptic: true)
            primaryTrackpadTouchID = st.id
            session = .trackpadMove
            smoothedVelocity = .zero
            intents.append(.beginPan)
            if let ts = movedTimestamps[st.id] {
                st.lastTime = ts
            }
            st.lastPoint = st.currentPoint
            touches[st.id] = st
        }
        return intents
    }

    // MARK: - Locked Trackpad 1/2/3-Finger Gestures

    private mutating func handleLockedTrackpadTouchBegan(
        sample: TouchSample,
        loc: Point,
        now: TimeInterval
    ) -> [TrackpadIntent] {
        insertTouch(TrackedTouch(
            id: sample.id,
            keyID: nil,
            isKeyRepeatable: false,
            startPoint: loc,
            startTime: sample.timestamp,
            currentPoint: loc,
            lastPoint: loc,
            lastTime: sample.timestamp
        ))

        var intents: [TrackpadIntent] = []
        switch session {
        case .idle:
            clearTrackpadDeadlines()
            session = .trackpadPendingTap
            primaryTrackpadTouchID = sample.id
            pendingTrackpadMaxTouches = 1
            pendingTrackpadStartTime = now
            smoothedVelocity = .zero
            if let lastTap = lastSingleTapTime {
                let dtFromTap = now - lastTap
                let distFromTap = hypot(loc.x - lastSingleTapPoint.x, loc.y - lastSingleTapPoint.y)
                isDoubleTapDragCandidate = (dtFromTap <= T.doubleTapWindowSec && distFromTap <= T.doubleTapMaxDistance)
            } else {
                isDoubleTapDragCandidate = false
            }
            if !isDoubleTapDragCandidate && !isPhysicalButtonHeld {
                longPressRightClickDeadline = now + T.longPressRightClickSec
            }

        case .trackpadPendingTap:
            clearTrackpadDeadlines()
            pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, touches.count)
            isDoubleTapDragCandidate = false
            let active = orderedTouches
            if active.count == 2 {
                let mid = Self.midpoint(active[0].currentPoint, active[1].currentPoint)
                initialTwoFingerCentroid = mid
                lastScrollCentroid = mid
                initialPinchSpan = Self.distance(active[0].currentPoint, active[1].currentPoint)
                lastPinchSpan = initialPinchSpan
            } else if active.count >= 3 {
                enterThreeFingerPending()
            }

        case .trackpadMove:
            if touches.count == 2 {
                beginGlideAssistPending(assistID: sample.id, now: now)
            } else if touches.count >= 3 {
                clearTrackpadDeadlines()
                intents.append(.endPan)
                pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, touches.count)
                enterThreeFingerPending()
            }

        case .trackpadScroll:
            if touches.count >= 3 && (now - scrollStartTime) <= T.threeFingerUpgradeWindowSec {
                intents.append(.resetScroll)
                pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, touches.count)
                enterThreeFingerPending()
            }

        case .trackpadThreeFingerPending:
            pendingTrackpadMaxTouches = max(pendingTrackpadMaxTouches, touches.count)

        default:
            break
        }

        return intents
    }

    private mutating func enterThreeFingerPending() {
        session = .trackpadThreeFingerPending
        let pts = orderedTouches.map(\.currentPoint)
        threeFingerStartCentroid = Self.centroid(pts)
        threeFingerSwitchLastX = threeFingerStartCentroid.x
    }

    private mutating func evaluateLockedTrackpadPendingTap(
        movedTimestamps: [Int: TimeInterval],
        now: TimeInterval
    ) -> [TrackpadIntent] {
        let active = orderedTouches
        if active.count >= 3 {
            enterThreeFingerPending()
            return evaluateThreeFingerPending()
        }

        if active.count == 2 {
            let t1 = active[0]
            let t2 = active[1]
            let d1 = t1.displacementFromStart
            let d2 = t2.displacementFromStart
            let len1 = t1.distanceFromStart
            let len2 = t2.distanceFromStart
            let centroidNow = Self.midpoint(t1.currentPoint, t2.currentPoint)
            let centroidDist = hypot(
                centroidNow.x - initialTwoFingerCentroid.x,
                centroidNow.y - initialTwoFingerCentroid.y
            )
            let spanNow = Self.distance(t1.currentPoint, t2.currentPoint)
            let spanDelta = spanNow - initialPinchSpan
            let spanRatio = abs(spanDelta) / max(initialPinchSpan, T.twoFingerPinchMinInitialSpan)

            let bothMoved = (len1 >= T.twoFingerMinFingerTravel && len2 >= T.twoFingerMinFingerTravel)
            let cosSim: Double = bothMoved
                ? (d1.x * d2.x + d1.y * d2.y) / max(1e-4, len1 * len2)
                : 0.0

            let isOpposingPinch = bothMoved
                && cosSim < T.twoFingerOpposingCosMax
                && (spanRatio >= T.twoFingerPinchMinRatioDelta || abs(spanDelta) >= T.twoFingerPinchMinDelta)
            let isAnchoredPinch = !bothMoved
                && abs(spanDelta) >= T.twoFingerPinchMinDelta
                && abs(spanDelta) > centroidDist * T.twoFingerAnchoredSpanVsCentroidRatio

            if isOpposingPinch || isAnchoredPinch {
                clearTrackpadDeadlines()
                session = .trackpadLocalZoom
                lastPinchSpan = spanNow
                lastZoomCentroid = centroidNow
                return [.zoomStarted]
            }
            if centroidDist >= T.lockedScrollCentroidThreshold && bothMoved && cosSim > T.lockedScrollCoDirectionalCosMin {
                clearTrackpadDeadlines()
                session = .trackpadScroll
                scrollStartTime = now
                lastScrollTime = now
                scrollVelocity = .zero
                lastScrollCentroid = centroidNow
                return [.resetScroll]
            }
            return []
        }

        if active.count == 1, var st = active.first {
            let threshold = isDoubleTapDragCandidate ? T.doubleTapDragMoveThreshold : T.lockedMoveThreshold
            if st.distanceFromStart >= threshold {
                clearTrackpadDeadlines()
                smoothedVelocity = .zero
                primaryTrackpadTouchID = st.id
                var intents: [TrackpadIntent] = []
                if isDoubleTapDragCandidate {
                    isDoubleTapDragCandidate = false
                    session = .trackpadTapHoldDrag
                    intents.append(.beginTapHoldDrag)
                    // Include initial drag delta when crossing the 5pt double-tap-drag threshold
                    intents += emitMove(for: &st, timestamp: movedTimestamps[st.id], sensitivity: T.tapHoldDragSensitivity)
                } else {
                    session = .trackpadMove
                    intents.append(.beginPan)
                    if let ts = movedTimestamps[st.id] {
                        st.lastTime = ts
                    }
                    st.lastPoint = st.currentPoint
                }
                touches[st.id] = st
                return intents
            }
        }
        return []
    }

    private mutating func processTwoFingerLocalZoom() -> [TrackpadIntent] {
        let active = orderedTouches
        guard active.count >= 2 else { return [] }
        let spanNow = Self.distance(active[0].currentPoint, active[1].currentPoint)
        let centroidNow = Self.midpoint(active[0].currentPoint, active[1].currentPoint)

        var ratio = 1.0
        if lastPinchSpan > T.twoFingerZoomMinActiveSpan {
            let candidate = spanNow / max(lastPinchSpan, T.twoFingerZoomMinActiveSpan)
            if abs(candidate - 1.0) > T.twoFingerZoomRatioDeadband {
                ratio = candidate
            }
        }
        lastPinchSpan = spanNow

        let panDX = centroidNow.x - lastZoomCentroid.x
        let panDY = centroidNow.y - lastZoomCentroid.y
        lastZoomCentroid = centroidNow

        guard ratio != 1.0 || panDX != 0 || panDY != 0 else { return [] }
        return [.zoomViewport(scaleMultiplier: ratio, panDX: panDX, panDY: panDY)]
    }

    private mutating func evaluateThreeFingerPending() -> [TrackpadIntent] {
        let active = orderedTouches
        guard active.count >= 3 else { return [] }

        let nowCentroid = Self.centroid(active.map(\.currentPoint))
        let dx = nowCentroid.x - threeFingerStartCentroid.x
        let dy = nowCentroid.y - threeFingerStartCentroid.y

        let movedCount = active.filter { $0.distanceFromStart >= T.threeFingerMinPerFinger }.count
        guard movedCount >= 3 else { return [] }

        if abs(dy) >= T.threeFingerSwipeVerticalThreshold && abs(dy) > abs(dx) * T.threeFingerAxisDominanceRatio {
            session = .trackpadThreeFingerCommitted
            let shortcut: RemoteShortcut = dy < 0 ? .taskView : .showDesktop
            return [.performShortcut(shortcut, haptic: .modeSwitch)]
        }

        if abs(dx) >= T.threeFingerSwipeHorizontalThreshold && abs(dx) > abs(dy) * T.threeFingerAxisDominanceRatio {
            threeFingerSwitchLastX = nowCentroid.x
            session = .trackpadThreeFingerWindowSwitch
            return [.performShortcut(.windowSwitchBegin(forward: dx > 0), haptic: .modeSwitch)]
        }

        return []
    }

    private mutating func processThreeFingerWindowSwitch() -> [TrackpadIntent] {
        let active = orderedTouches
        guard active.count >= 2 else { return [] }
        let nowCentroid = Self.centroid(active.map(\.currentPoint))
        var stepDx = nowCentroid.x - threeFingerSwitchLastX
        var intents: [TrackpadIntent] = []
        while abs(stepDx) >= T.threeFingerWindowStepX {
            let forward = stepDx > 0
            intents.append(.performShortcut(.windowSwitchStep(forward: forward), haptic: .step))
            threeFingerSwitchLastX += forward ? T.threeFingerWindowStepX : -T.threeFingerWindowStepX
            stepDx = nowCentroid.x - threeFingerSwitchLastX
        }
        return intents
    }

    private mutating func beginGlideAssistPending(assistID: Int, now: TimeInterval) {
        assistClickTouchID = assistID
        assistClickStartTime = now
        glideAssistHoldDeadline = now + T.assistHoldDragSec
        session = .trackpadGlideAssistPending
        let active = orderedTouches
        if active.count == 2 {
            let mid = Self.midpoint(active[0].currentPoint, active[1].currentPoint)
            initialTwoFingerCentroid = mid
            lastScrollCentroid = mid
            initialPinchSpan = Self.distance(active[0].currentPoint, active[1].currentPoint)
            lastPinchSpan = initialPinchSpan
        }
    }

    private mutating func evaluateGlideAssistPending(
        movedTimestamps: [Int: TimeInterval],
        now: TimeInterval
    ) -> [TrackpadIntent] {
        var intents = processSingleFingerTrackpadMove(movedTimestamps: movedTimestamps)
        guard let assistID = assistClickTouchID, let assist = touches[assistID] else { return intents }
        if assist.distanceFromStart >= T.assistMaxTapMove {
            glideAssistHoldDeadline = nil
            assistClickTouchID = nil
            intents.append(.endPan)
            let active = orderedTouches
            if active.count >= 2 {
                lastScrollCentroid = Self.midpoint(active[0].currentPoint, active[1].currentPoint)
            }
            scrollStartTime = now
            lastScrollTime = now
            scrollVelocity = .zero
            intents.append(.resetScroll)
            session = .trackpadScroll
        }
        return intents
    }

    private mutating func processSingleFingerTrackpadMove(
        movedTimestamps: [Int: TimeInterval]
    ) -> [TrackpadIntent] {
        let resolvedID: Int?
        if let primary = primaryTrackpadTouchID, touches[primary] != nil {
            resolvedID = primary
        } else {
            resolvedID = touchOrder.first
            primaryTrackpadTouchID = resolvedID
        }
        guard let id = resolvedID, var st = touches[id] else { return [] }
        let sensitivity = (session == .trackpadTapHoldDrag) ? T.tapHoldDragSensitivity : T.normalMoveSensitivity
        let intents = emitMove(for: &st, timestamp: movedTimestamps[id], sensitivity: sensitivity)
        touches[id] = st
        return intents
    }

    private mutating func emitMove(
        for st: inout TrackedTouch,
        timestamp: TimeInterval?,
        sensitivity: Double
    ) -> [TrackpadIntent] {
        let dx = st.currentPoint.x - st.lastPoint.x
        let dy = st.currentPoint.y - st.lastPoint.y
        guard dx != 0 || dy != 0 else { return [] }

        var dt = 1.0 / 60.0
        if let ts = timestamp {
            let rawDt = ts - st.lastTime
            if rawDt > 0.001 && rawDt < 0.2 {
                dt = rawDt
            }
            st.lastTime = ts
        }

        let instantVX = dx / dt
        let instantVY = dy / dt
        smoothedVelocity = Point(
            x: smoothedVelocity.x * 0.62 + instantVX * 0.38,
            y: smoothedVelocity.y * 0.62 + instantVY * 0.38
        )
        st.lastPoint = st.currentPoint
        return [.moveCursor(
            dx: dx,
            dy: dy,
            velocityX: smoothedVelocity.x,
            velocityY: smoothedVelocity.y,
            sensitivity: sensitivity
        )]
    }

    private mutating func processTwoFingerTrackpadScroll(now: TimeInterval) -> [TrackpadIntent] {
        let active = orderedTouches
        guard active.count >= 2 else { return [] }
        let centroid = Self.midpoint(active[0].currentPoint, active[1].currentPoint)
        let dx = centroid.x - lastScrollCentroid.x
        let dy = centroid.y - lastScrollCentroid.y
        lastScrollCentroid = centroid
        let dt = max(0.004, min(0.08, now - lastScrollTime))
        lastScrollTime = now
        let instVx = dx / dt
        let instVy = dy / dt
        scrollVelocity = Point(
            x: scrollVelocity.x * 0.45 + instVx * 0.55,
            y: scrollVelocity.y * 0.45 + instVy * 0.55
        )
        guard dx != 0 || dy != 0 else { return [] }
        return [.scroll(dx: dx, dy: dy)]
    }

    // MARK: - Private State & Cleanup Helpers

    private var orderedTouches: [TrackedTouch] {
        touchOrder.compactMap { touches[$0] }
    }

    private mutating func insertTouch(_ touch: TrackedTouch) {
        if touches[touch.id] == nil {
            touchOrder.append(touch.id)
        }
        touches[touch.id] = touch
    }

    private mutating func removeTouch(id: Int) -> TrackedTouch? {
        touchOrder.removeAll { $0 == id }
        return touches.removeValue(forKey: id)
    }

    private mutating func clearTrackpadDeadlines() {
        longPressRightClickDeadline = nil
        glideAssistHoldDeadline = nil
    }

    private mutating func commitAllPendingKeysToTyping(now: TimeInterval) -> [TrackpadIntent] {
        session = .typing
        let idsByStart = orderedTouches.sorted { $0.startTime < $1.startTime }.map(\.id)
        var intents: [TrackpadIntent] = []
        for id in idsByStart {
            intents += commitKeyDown(forTouchID: id, now: now)
        }
        return intents
    }

    private mutating func commitKeyDown(forTouchID id: Int, now: TimeInterval) -> [TrackpadIntent] {
        guard var t = touches[id], !t.isCommittedKey else { return [] }
        t.isCommittedKey = true
        t.pendingHoldCommitTime = nil
        if t.isKeyRepeatable && t.keyID != nil {
            let alreadyHeld = max(0, now - t.startTime)
            let remainingDelay = max(T.keyRepeatPostHoldDelaySec, T.keyRepeatInitialDelaySec - alreadyHeld)
            t.nextRepeatTime = now + remainingDelay
        }
        touches[id] = t
        guard let keyID = t.keyID else { return [] }
        return [
            .setKeyVisualPressed(keyID: keyID, pressed: true),
            .keyDown(keyID: keyID)
        ]
    }

    private mutating func cancelAllPendingKeyVisuals() -> [TrackpadIntent] {
        var intents: [TrackpadIntent] = []
        for id in touchOrder {
            guard var t = touches[id] else { continue }
            t.pendingHoldCommitTime = nil
            t.nextRepeatTime = nil
            touches[id] = t
            if let keyID = t.keyID {
                intents.append(.setKeyVisualPressed(keyID: keyID, pressed: false))
            }
        }
        return intents
    }

    private mutating func abortTypingTouches() -> [TrackpadIntent] {
        var intents: [TrackpadIntent] = []
        for t in orderedTouches {
            if let keyID = t.keyID {
                intents.append(.setKeyVisualPressed(keyID: keyID, pressed: false))
                if t.isCommittedKey {
                    intents.append(.keyUp(keyID: keyID))
                }
            }
        }
        touches.removeAll()
        touchOrder.removeAll()
        if session == .pendingDisambiguation || session == .typing {
            session = .idle
        }
        return intents
    }

    private mutating func cancelActiveTrackpadSession() -> [TrackpadIntent] {
        clearTrackpadDeadlines()
        scrollVelocity = .zero
        momentumVelocity = .zero
        var intents: [TrackpadIntent] = []
        switch session {
        case .trackpadMove, .trackpadGlideAssistPending:
            intents.append(.endPan)
        case .trackpadGlideAssistDrag:
            intents.append(.releaseButton(.left))
            intents.append(.endPan)
        case .trackpadTapHoldDrag:
            intents.append(.endTapHoldDrag)
        case .trackpadLocalZoom:
            intents.append(.snapViewportOverview)
        case .trackpadThreeFingerWindowSwitch:
            intents.append(.performShortcut(.windowSwitchEnd, haptic: .none))
        case .idle, .pendingDisambiguation, .typing, .trackpadPendingTap,
             .trackpadRightClickCommitted, .trackpadScroll,
             .trackpadThreeFingerPending, .trackpadThreeFingerCommitted:
            break
        }
        intents.append(.resetScroll)
        if session != .pendingDisambiguation && session != .typing {
            touches.removeAll()
            touchOrder.removeAll()
            session = .idle
        }
        primaryTrackpadTouchID = nil
        assistClickTouchID = nil
        isDoubleTapDragCandidate = false
        pendingTrackpadMaxTouches = 0
        return intents
    }

    private mutating func finishTemporaryTrackpadIfNeeded() -> [TrackpadIntent] {
        guard !isTrackpadLocked, !isPhysicalButtonHeld else { return [] }
        return transitionSurface(to: .keyboard, animated: true, haptic: false)
    }

    private mutating func transitionSurface(
        to next: DeckSurfaceMode,
        animated: Bool,
        haptic: Bool
    ) -> [TrackpadIntent] {
        guard surfaceMode != next else { return [] }
        surfaceMode = next
        return [.setSurfaceMode(next, animated: animated, haptic: haptic)]
    }

    private static func midpoint(_ a: Point, _ b: Point) -> Point {
        Point(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5)
    }

    private static func distance(_ a: Point, _ b: Point) -> Double {
        hypot(a.x - b.x, a.y - b.y)
    }

    private static func centroid(_ points: [Point]) -> Point {
        guard !points.isEmpty else { return .zero }
        var sx = 0.0
        var sy = 0.0
        for p in points {
            sx += p.x
            sy += p.y
        }
        let n = Double(points.count)
        return Point(x: sx / n, y: sy / n)
    }
}
