import SwiftUI
import UIKit

/// Dual-mode laptop C-deck surface adapter:
/// Converts `UITouch` events into `TouchSample`, drives periodic `tick` via `CADisplayLink`,
/// and dispatches `TrackpadIntent` outputs from `TrackpadGestureMachine` to `PointerController`,
/// `KeyboardController`, and `ViewportCamera`.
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
            modifierPhases: keyboard.modifierPhases,
            capsLockOn: keyboard.capsLockIndicator,
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked,
            isDragHighlighted: pointer.dragLockEnabled || pointer.isLeftButtonHeld,
            isAnyPhysicalButtonHeld: pointer.isLeftButtonHeld || pointer.isRightButtonHeld,
            theme: theme
        )
    }
}

@MainActor
public final class UnifiedLaptopDeckUIView: UIView {
    private final class ModifierTouch {
        let cap: KeyCap
        let modifier: ModifierKey
        let startPoint: CGPoint
        let startTime: TimeInterval
        let baselineRadius: CGFloat
        var forceTriggered: Bool = false

        init(cap: KeyCap, modifier: ModifierKey, point: CGPoint, time: TimeInterval, radius: CGFloat) {
            self.cap = cap
            self.modifier = modifier
            self.startPoint = point
            self.startTime = time
            self.baselineRadius = max(radius, CGFloat(InteractionTuning.Modifier.areaSurgeMinBaselineRadius))
        }
    }

    @MainActor
    private final class DeckDisplayLinkProxy: NSObject {
        weak var owner: UnifiedLaptopDeckUIView?

        @objc func step() {
            owner?.handleDisplayLink()
        }
    }

    private let keyboard: KeyboardController
    private let pointer: PointerController
    private let camera: ViewportCamera
    private let clock: any DecktopClock

    private let trackpadPlateView = TrackpadPlateView()
    private let keycapCanvasView = KeycapCanvasView()

    private var gestureMachine: TrackpadGestureMachine
    private var renderedSurfaceMode: DeckSurfaceMode
    private var knownCapsByID: [String: KeyCap] = [:]
    private var modifierTouches: [ObjectIdentifier: ModifierTouch] = [:]
    private let displayLinkProxy = DeckDisplayLinkProxy()
    private var displayLink: CADisplayLink?

    public init(
        keyboard: KeyboardController,
        pointer: PointerController,
        camera: ViewportCamera,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        theme: DeckTheme = DeckTheme.preset(for: .modernDark),
        clock: any DecktopClock = SystemClock()
    ) {
        self.keyboard = keyboard
        self.pointer = pointer
        self.camera = camera
        self.clock = clock
        let machine = TrackpadGestureMachine(
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked
        )
        self.gestureMachine = machine
        self.renderedSurfaceMode = machine.surfaceMode
        super.init(frame: .zero)

        isMultipleTouchEnabled = true
        isOpaque = false
        clipsToBounds = false
        backgroundColor = .clear

        displayLinkProxy.owner = self

        trackpadPlateView.isUserInteractionEnabled = false
        keycapCanvasView.isUserInteractionEnabled = false
        trackpadPlateView.applyTheme(theme)
        keycapCanvasView.applyTheme(theme)
        addSubview(trackpadPlateView)
        addSubview(keycapCanvasView)

        let initialRows = keyboard.currentRows()
        rebuildKnownCaps(from: initialRows)
        keycapCanvasView.configure(
            osKind: keyboard.activeOS,
            densityMode: keyboard.densityMode,
            compactLayer: keyboard.compactLayer,
            rows: initialRows,
            modifierPhases: keyboard.modifierPhases,
            capsLockOn: keyboard.capsLockIndicator
        )

        trackpadPlateView.setShowGestureHint(machine.isTrackpadLocked)
        applySurfaceVisuals(machine.surfaceMode)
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
            displayLink?.invalidate()
            displayLink = nil
            cancelAll()
        }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        updateDisplayLink()
    }

    public func sync(
        osKind: RemoteKeyboardOS,
        densityMode: KeyboardDensityMode,
        compactLayer: CompactKeyboardLayer,
        rows: [KeyboardRow],
        modifierPhases: [ModifierKey: ModifierPhase],
        capsLockOn: Bool,
        enableTrackpadMorph: Bool,
        isTrackpadLocked: Bool,
        isDragHighlighted: Bool,
        isAnyPhysicalButtonHeld: Bool,
        theme: DeckTheme
    ) {
        let effectiveLock = enableTrackpadMorph && isTrackpadLocked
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
            capsLockOn: capsLockOn
        )
        if layoutChanged {
            cancelAll()
            rebuildKnownCaps(from: rows)
        }

        let intents = gestureMachine.updateConfiguration(
            enableTrackpadMorph: enableTrackpadMorph,
            isTrackpadLocked: isTrackpadLocked,
            isPhysicalButtonHeld: isAnyPhysicalButtonHeld,
            hasActiveModifierTouch: !modifierTouches.isEmpty
        )
        apply(intents, morphDuration: 0.14)
        updateDisplayLink()
    }

    // MARK: - Touch Handling

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = clock.now
        var samples: [TouchSample] = []

        for touch in touches {
            let loc = touch.location(in: self)
            let rawID = ObjectIdentifier(touch)

            if !(gestureMachine.enableTrackpadMorph && gestureMachine.isTrackpadLocked)
                && !(gestureMachine.enableTrackpadMorph && gestureMachine.isPhysicalButtonHeld)
                && gestureMachine.surfaceMode == .keyboard
            {
                let hitCap = keycapCanvasView.cap(at: loc)
                if let cap = hitCap, let modifier = cap.modifier {
                    modifierTouches[rawID] = ModifierTouch(
                        cap: cap,
                        modifier: modifier,
                        point: loc,
                        time: touch.timestamp,
                        radius: touch.majorRadius
                    )
                    gestureMachine.hasActiveModifierTouch = true
                    apply(gestureMachine.cancelScrollMomentum(), morphDuration: 0)
                    keycapCanvasView.setKeyPressed(cap.id, pressed: true)
                    keyboard.modifierTouchDown(modifier)
                    updateDisplayLink()
                    syncModifierVisuals()
                    continue
                }

                if let cap = hitCap {
                    knownCapsByID[cap.id] = cap
                }
                let isFastEdge = hitCap.map {
                    $0.key == .backspace || $0.key == .delete || $0.key == .enter || $0.role == .navigation
                } ?? false
                samples.append(TouchSample(
                    id: Int(bitPattern: rawID),
                    x: Double(loc.x),
                    y: Double(loc.y),
                    timestamp: touch.timestamp,
                    keyID: hitCap?.id,
                    isKeyRepeatable: hitCap?.repeatable ?? false,
                    isFastEdgeKey: isFastEdge
                ))
            } else {
                samples.append(TouchSample(
                    id: Int(bitPattern: rawID),
                    x: Double(loc.x),
                    y: Double(loc.y),
                    timestamp: touch.timestamp
                ))
            }
        }

        if !samples.isEmpty {
            let intents = gestureMachine.began(samples, now: now)
            apply(intents, morphDuration: 0.10)
            updateTrackpadHalosIfVisible()
            updateDisplayLink()
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        let now = clock.now
        var samples: [TouchSample] = []

        for touch in touches {
            let rawID = ObjectIdentifier(touch)
            if let mod = modifierTouches[rawID] {
                evaluateModifierForcePress(mod: mod, touch: touch)
                continue
            }
            let loc = touch.location(in: self)
            samples.append(TouchSample(
                id: Int(bitPattern: rawID),
                x: Double(loc.x),
                y: Double(loc.y),
                timestamp: touch.timestamp
            ))
        }

        if !samples.isEmpty {
            let intents = gestureMachine.moved(samples, now: now)
            apply(intents, morphDuration: 0.10)
            updateTrackpadHalosIfVisible()
            updateDisplayLink()
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: false)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finishTouches(touches, cancelled: true)
    }

    private func finishTouches(_ touches: Set<UITouch>, cancelled: Bool) {
        let now = clock.now
        var modifierDirty = false
        var samples: [TouchSample] = []

        for touch in touches {
            let rawID = ObjectIdentifier(touch)
            if let mod = modifierTouches.removeValue(forKey: rawID) {
                let stillHeld = modifierTouches.values.contains { $0.modifier == mod.modifier }
                if !stillHeld {
                    keycapCanvasView.setKeyPressed(mod.cap.id, pressed: false)
                    keyboard.modifierTouchUp(mod.modifier)
                }
                gestureMachine.hasActiveModifierTouch = !modifierTouches.isEmpty
                modifierDirty = true
                continue
            }

            let loc = touch.location(in: self)
            samples.append(TouchSample(
                id: Int(bitPattern: rawID),
                x: Double(loc.x),
                y: Double(loc.y),
                timestamp: touch.timestamp
            ))
        }

        if !samples.isEmpty {
            let intents = gestureMachine.ended(samples, now: now, cancelled: cancelled)
            apply(intents, morphDuration: 0.14)
        }
        if modifierDirty {
            syncModifierVisuals()
        }
        updateTrackpadHalosIfVisible()
        updateDisplayLink()
    }

    // MARK: - Single Teardown & Intent Dispatch

    private func cancelAll() {
        let intents = gestureMachine.cancelAll()
        apply(intents, morphDuration: 0)

        for mod in modifierTouches.values {
            keycapCanvasView.setKeyPressed(mod.cap.id, pressed: false)
        }
        modifierTouches.removeAll()
        gestureMachine.hasActiveModifierTouch = false
        keycapCanvasView.clearAllPressedKeys()
        keyboard.releaseAllKeys()
        syncModifierVisuals()
        trackpadPlateView.updateTouchPoints([], mode: .normal)
        updateDisplayLink()
    }

    private func apply(_ intents: [TrackpadIntent], morphDuration: TimeInterval) {
        for intent in intents {
            switch intent {
            case let .setSurfaceMode(mode, animated, haptic):
                setSurfacePresentation(mode, duration: animated ? morphDuration : 0, haptic: haptic)

            case let .setKeyVisualPressed(keyID, pressed):
                keycapCanvasView.setKeyPressed(keyID, pressed: pressed)

            case let .keyDown(keyID):
                if let cap = knownCapsByID[keyID] {
                    keyboard.physicalKeyDown(cap)
                    syncModifierVisuals()
                }

            case let .keyRepeat(keyID):
                if let cap = knownCapsByID[keyID] {
                    keyboard.physicalKeyRepeat(cap)
                }

            case let .keyUp(keyID):
                if let cap = knownCapsByID[keyID] {
                    keyboard.physicalKeyUp(cap)
                }

            case .promoteModifiersForPointer:
                keyboard.promotePendingModifiersForPointerAction()
                syncModifierVisuals()

            case .beginPan:
                pointer.beginTrackpadPan()

            case let .moveCursor(dx, dy, velocityX, velocityY, sensitivity):
                pointer.moveCursorByTrackpad(
                    translation: CGPoint(x: dx, y: dy),
                    velocity: CGPoint(x: velocityX, y: velocityY),
                    sensitivity: CGFloat(sensitivity)
                )
                camera.followCursorEdgePush(remotePoint: pointer.remotePosition)

            case .endPan:
                pointer.endTrackpadPan()

            case .beginTapHoldDrag:
                pointer.beginTapHoldDrag()

            case .endTapHoldDrag:
                pointer.endTapHoldDrag()

            case let .pressButton(button, dragHaptic):
                pointer.pressButton(button, haptic: dragHaptic ? .dragGrab : .mouseDown)

            case let .releaseButton(button):
                pointer.releaseButton(button)

            case let .tapButton(button):
                pointer.tapButton(button)

            case let .scroll(dx, dy):
                pointer.scroll(delta: CGPoint(x: dx, y: dy))

            case .resetScroll:
                pointer.resetScrollAccumulator()

            case .zoomStarted:
                HapticFeedback.trackpadMorph()

            case let .zoomViewport(scaleMultiplier, panDX, panDY):
                if scaleMultiplier != 1.0 {
                    let anchor = CGPoint(
                        x: pointer.remotePosition.x / max(1, camera.desktopSize.width),
                        y: pointer.remotePosition.y / max(1, camera.desktopSize.height)
                    )
                    camera.applyManualZoom(scaleMultiplier: CGFloat(scaleMultiplier), anchorNormalized: anchor)
                }
                if (panDX != 0 || panDY != 0), bounds.width > 1, bounds.height > 1 {
                    camera.applyManualPan(deltaNormalized: CGPoint(
                        x: CGFloat(panDX) / bounds.width,
                        y: CGFloat(panDY) / bounds.height
                    ))
                }

            case .snapViewportOverview:
                camera.snapToOverviewIfNearNormal()

            case let .performShortcut(shortcut, haptic):
                switch haptic {
                case .modeSwitch:
                    HapticFeedback.modeSwitch()
                case .step:
                    HapticFeedback.keyTap()
                case .none:
                    break
                }
                keyboard.perform(shortcut)
            }
        }
    }

    // MARK: - DisplayLink, Modifier Force Press & Presentation

    private func updateDisplayLink() {
        let needsTick = window != nil && (keyboard.hasPendingModifierLockTimer || gestureMachine.needsPeriodicTick)
        if needsTick {
            if displayLink == nil {
                let link = CADisplayLink(target: displayLinkProxy, selector: #selector(DeckDisplayLinkProxy.step))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            displayLink?.isPaused = false
        } else {
            displayLink?.isPaused = true
        }
    }

    private func handleDisplayLink() {
        if keyboard.hasPendingModifierLockTimer, keyboard.tickModifiers() {
            syncModifierVisuals()
            triggerModifierElasticVisualPulse()
        }
        if gestureMachine.needsPeriodicTick {
            let intents = gestureMachine.tick(now: clock.now)
            apply(intents, morphDuration: 0.10)
        }
        updateDisplayLink()
    }

    private func evaluateModifierForcePress(mod: ModifierTouch, touch: UITouch) {
        guard !mod.forceTriggered else { return }
        let loc = touch.location(in: self)
        let moveDist = hypot(loc.x - mod.startPoint.x, loc.y - mod.startPoint.y)
        guard Double(moveDist) <= InteractionTuning.Modifier.forcePressMaxMoveDistance else { return }

        let elapsed = touch.timestamp - mod.startTime
        let hardwareForceHit = touch.maximumPossibleForce > 0
            && Double(touch.force / touch.maximumPossibleForce) >= InteractionTuning.Modifier.forcePressNormalizedThreshold
        let areaSurgeHit = elapsed >= InteractionTuning.Modifier.areaSurgeMinElapsedSec
            && elapsed <= InteractionTuning.Modifier.areaSurgeMaxElapsedSec
            && touch.majorRadius > 0
            && Double(touch.majorRadius / mod.baselineRadius) >= InteractionTuning.Modifier.areaSurgeMinRadiusRatio
            && Double(touch.majorRadius - mod.baselineRadius) >= InteractionTuning.Modifier.areaSurgeMinRadiusDelta

        guard hardwareForceHit || areaSurgeHit else { return }
        mod.forceTriggered = true
        keyboard.modifierForcePress(mod.modifier)
        updateDisplayLink()
        syncModifierVisuals()
        triggerModifierElasticVisualPulse()
    }

    private func applySurfaceVisuals(_ state: DeckSurfaceMode) {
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

    private func setSurfacePresentation(_ next: DeckSurfaceMode, duration: TimeInterval, haptic: Bool) {
        guard renderedSurfaceMode != next else { return }
        renderedSurfaceMode = next
        if haptic && next == .trackpad {
            HapticFeedback.trackpadMorph()
        }

        if duration <= 0.001 {
            applySurfaceVisuals(next)
        } else {
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                self.applySurfaceVisuals(next)
            }
        }

        if next != .trackpad {
            trackpadPlateView.updateTouchPoints([], mode: .normal)
        }
    }

    private func triggerModifierElasticVisualPulse() {
        guard renderedSurfaceMode == .keyboard else { return }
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
                if self.renderedSurfaceMode == .keyboard {
                    self.keycapCanvasView.transform = .identity
                }
            }
        }
    }

    private func rebuildKnownCaps(from rows: [KeyboardRow]) {
        knownCapsByID.removeAll(keepingCapacity: true)
        for row in rows {
            for cap in row.items {
                knownCapsByID[cap.id] = cap
            }
        }
    }

    private func syncModifierVisuals() {
        keycapCanvasView.updateModifierState(
            modifierPhases: keyboard.modifierPhases,
            capsLockOn: keyboard.capsLockIndicator
        )
    }

    private func updateTrackpadHalosIfVisible() {
        guard renderedSurfaceMode == .trackpad else { return }
        let localPoints = gestureMachine.activeTouchLocations.map {
            convert(CGPoint(x: $0.x, y: $0.y), to: trackpadPlateView)
        }
        trackpadPlateView.updateTouchPoints(localPoints, mode: gestureMachine.haloStyle)
    }
}
