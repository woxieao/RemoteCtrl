import SwiftUI
import UIKit

/// Hardware-inspired physical laptop keyboard powered by UIKit multi-touch.
/// Supports both Compact 5-Row (65% default) and Full 6-Row layouts, real RDP hardware scancodes,
/// and unified modifier ergonomics (single-tap sticky highlight + 240ms H1 rigid-detent continuous hold).
public struct HardwareLaptopKeyboardView: UIViewRepresentable {
    public let keyboard: KeyboardController

    public init(keyboard: KeyboardController) {
        self.keyboard = keyboard
    }

    public func makeUIView(context: Context) -> HardwareLaptopKeyboardUIView {
        HardwareLaptopKeyboardUIView(keyboard: keyboard)
    }

    public func updateUIView(_ uiView: HardwareLaptopKeyboardUIView, context: Context) {
        uiView.sync(
            osKind: keyboard.activeOS,
            density: keyboard.density,
            rows: keyboard.layout.makeRows(density: keyboard.density),
            modifierPhases: keyboard.hardwareModifierPhases,
            fnPhase: keyboard.fnPhase,
            capsLockOn: keyboard.capsLockIndicator
        )
    }
}

@MainActor
public final class HardwareLaptopKeyboardUIView: UIView {
    private struct KeySlot {
        let cap: KeyCap
        let frame: CGRect
        let isCompactHeight: Bool
    }

    private final class ActiveTouch {
        let cap: KeyCap
        var asyncTask: Task<Void, Never>?

        init(cap: KeyCap) {
            self.cap = cap
        }

        func cancelTask() {
            asyncTask?.cancel()
            asyncTask = nil
        }
    }

    private let keyboard: KeyboardController
    private var currentOS: RemoteKeyboardOS
    private var currentDensity: KeyboardLayoutDensity
    private var rows: [KeyboardRow]
    private var slots: [KeySlot] = []
    private var activeTouches: [ObjectIdentifier: ActiveTouch] = [:]
    private var pressedKeyIDs: Set<String> = []
    private var modifierPhases: [String: HardwareModifierPhase] = [:]
    private var fnPhase: HardwareModifierPhase = .off
    private var capsLockOn: Bool = false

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

    public init(keyboard: KeyboardController) {
        self.keyboard = keyboard
        self.currentOS = keyboard.activeOS
        self.currentDensity = keyboard.density
        self.rows = keyboard.layout.makeRows(density: keyboard.density)
        super.init(frame: .zero)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func sync(
        osKind: RemoteKeyboardOS,
        density: KeyboardLayoutDensity,
        rows: [KeyboardRow],
        modifierPhases: [String: HardwareModifierPhase],
        fnPhase: HardwareModifierPhase,
        capsLockOn: Bool
    ) {
        var needsRelayout = false
        var needsRedraw = false

        if osKind != currentOS || density != currentDensity {
            releaseAllActiveTouches()
            currentOS = osKind
            currentDensity = density
            self.rows = rows
            needsRelayout = true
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
        if needsRelayout {
            recomputeSlots()
        }
        if needsRedraw {
            setNeedsDisplay()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        recomputeSlots()
        setNeedsDisplay()
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            releaseAllActiveTouches()
        }
    }

    // MARK: - Slot Geometry Calculation

    private func recomputeSlots() {
        slots.removeAll(keepingCapacity: true)
        guard bounds.width > 20, bounds.height > 20, !rows.isEmpty else { return }

        let usableW = bounds.width - edgeInsetH * 2
        let totalRowGap = rowGap * CGFloat(max(0, rows.count - 1))
        let usableH = max(1, bounds.height - edgeInsetV * 2 - totalRowGap)
        let totalHeightWeight = rows.reduce(CGFloat(0)) { $0 + $1.heightWeight }

        var y = edgeInsetV
        for (rowIndex, row) in rows.enumerated() {
            let rowH = usableH * (row.heightWeight / max(0.01, totalHeightWeight))
            let totalWidthWeight = row.items.reduce(CGFloat(0)) { $0 + $1.widthWeight }
            let totalItemGap = keyGap * CGFloat(max(0, row.items.count - 1))
            let availW = max(1, usableW - totalItemGap)
            let compactRow = (currentDensity == .full && rowIndex == 0)

            var x = edgeInsetH
            for item in row.items {
                let itemW = availW * (item.widthWeight / max(0.01, totalWidthWeight))
                switch item {
                case let .single(cap):
                    slots.append(KeySlot(
                        cap: cap,
                        frame: CGRect(x: x, y: y, width: itemW, height: rowH),
                        isCompactHeight: compactRow
                    ))
                case let .stacked(top, bottom, _):
                    let innerGap: CGFloat = 2.0
                    let halfH = max(8, (rowH - innerGap) * 0.5)
                    slots.append(KeySlot(
                        cap: top,
                        frame: CGRect(x: x, y: y, width: itemW, height: halfH),
                        isCompactHeight: true
                    ))
                    slots.append(KeySlot(
                        cap: bottom,
                        frame: CGRect(x: x, y: y + halfH + innerGap, width: itemW, height: halfH),
                        isCompactHeight: true
                    ))
                }
                x += itemW + keyGap
            }
            y += rowH + rowGap
        }
    }

    private func slot(at point: CGPoint) -> KeySlot? {
        if let direct = slots.first(where: { $0.frame.contains(point) }) {
            return direct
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
        return best
    }

    // MARK: - Multi-Touch Hardware Key Handling

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        var dirty = false
        for touch in touches {
            let loc = touch.location(in: self)
            guard let hit = slot(at: loc) else { continue }
            let key = ObjectIdentifier(touch)
            let active = ActiveTouch(cap: hit.cap)
            activeTouches[key] = active
            pressedKeyIDs.insert(hit.cap.id)

            if hit.cap.isModifierOrFn {
                keyboard.hardwareModifierTouchDown(hit.cap)
                scheduleModifierHoldDetent(for: key, cap: hit.cap)
            } else {
                keyboard.physicalKeyDown(hit.cap)
                scheduleRepeatIfNeeded(for: key, cap: hit.cap)
            }
            dirty = true
        }
        if dirty {
            syncLocalPhasesFromController()
            setNeedsDisplay()
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouches(touches)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouches(touches)
    }

    private func endTouches(_ touches: Set<UITouch>) {
        var dirty = false
        for touch in touches {
            let key = ObjectIdentifier(touch)
            guard let active = activeTouches.removeValue(forKey: key) else { continue }
            active.cancelTask()
            let stillHeld = activeTouches.values.contains { $0.cap.id == active.cap.id }
            if !stillHeld {
                pressedKeyIDs.remove(active.cap.id)
                if active.cap.isModifierOrFn {
                    keyboard.hardwareModifierTouchUp(active.cap)
                } else {
                    keyboard.physicalKeyUp(active.cap)
                }
            }
            dirty = true
        }
        if dirty {
            syncLocalPhasesFromController()
            setNeedsDisplay()
        }
    }

    private func releaseAllActiveTouches() {
        for active in activeTouches.values {
            active.cancelTask()
        }
        activeTouches.removeAll()
        pressedKeyIDs.removeAll()
        keyboard.releaseAllKeys()
        syncLocalPhasesFromController()
        setNeedsDisplay()
    }

    private func syncLocalPhasesFromController() {
        modifierPhases = keyboard.hardwareModifierPhases
        fnPhase = keyboard.fnPhase
        capsLockOn = keyboard.capsLockIndicator
    }

    /// Fires H1 rigid detent + white hold border after 240ms continuous hold on a modifier/Fn key.
    private func scheduleModifierHoldDetent(for touchKey: ObjectIdentifier, cap: KeyCap) {
        guard let active = activeTouches[touchKey] else { return }
        active.asyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, let self, self.activeTouches[touchKey] != nil else { return }
            self.keyboard.hardwareModifierHoldDetentReached(cap)
            self.syncLocalPhasesFromController()
            self.setNeedsDisplay()
        }
    }

    private func scheduleRepeatIfNeeded(for touchKey: ObjectIdentifier, cap: KeyCap) {
        guard cap.repeatable, let active = activeTouches[touchKey] else { return }
        active.asyncTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(360))
            while !Task.isCancelled {
                guard let self, self.activeTouches[touchKey] != nil else { return }
                self.keyboard.physicalKeyRepeat(cap)
                try? await Task.sleep(for: .milliseconds(55))
            }
        }
    }

    // MARK: - Hardware Keycap Rendering

    public override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        for slot in slots {
            let cap = slot.cap
            let frame = slot.frame
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: HardwareModifierPhase = cap.isModifierOrFn
                ? (cap.role == .fnToggle ? fnPhase : (modifierPhases[cap.id] ?? .off))
                : .off
            let isCharKey = cap.role == .character

            let cornerRadius: CGFloat = slot.isCompactHeight ? 5.0 : 6.5
            let path = UIBezierPath(roundedRect: frame, cornerRadius: cornerRadius)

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

            // Crisp bright white border distinguishes continuous hold (.holding) from single-tap sticky (.latched)
            if modPhase == .holding {
                holdingBorderColor.setStroke()
                path.lineWidth = 1.6
            } else {
                borderColor.setStroke()
                path.lineWidth = 0.6
            }
            path.stroke()

            // CapsLock LED indicator dot
            if cap.role == .capsLock {
                let dotRect = CGRect(x: frame.minX + 6, y: frame.minY + 5, width: 4.5, height: 4.5)
                let dotColor = capsLockOn ? UIColor.systemGreen : UIColor.white.withAlphaComponent(0.18)
                dotColor.setFill()
                UIBezierPath(ovalIn: dotRect).fill()
            }

            drawLegend(for: slot, isHighlighted: isPressed || modPhase.isActive)
        }
    }

    private func drawLegend(for slot: KeySlot, isHighlighted: Bool) {
        let cap = slot.cap
        let frame = slot.frame
        let primaryColor = isHighlighted ? UIColor.white : UIColor.white.withAlphaComponent(0.92)
        let secondaryColor = UIColor.white.withAlphaComponent(isHighlighted ? 0.85 : 0.44)

        // Dynamic Fn legend swap (F1-F12, `~, Home/End/PgUp/PgDn, Ins)
        if fnPhase.isActive, let fnLabel = cap.fnLabel {
            let fontSize: CGFloat = slot.isCompactHeight ? 9.5 : 11.5
            drawCenteredText(fnLabel, in: frame, font: .systemFont(ofSize: fontSize, weight: .semibold), color: UIColor.systemCyan)
            return
        }

        if let sym = cap.symbolName {
            let pointSize: CGFloat = slot.isCompactHeight ? 11.0 : (cap.role == .navigation ? 12.5 : 14.0)
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            if let image = UIImage(systemName: sym, withConfiguration: config)?.withTintColor(primaryColor, renderingMode: .alwaysOriginal) {
                let sz = image.size
                let drawRect = CGRect(
                    x: frame.midX - sz.width * 0.5,
                    y: frame.midY - sz.height * 0.5,
                    width: sz.width,
                    height: sz.height
                )
                image.draw(in: drawRect)
                return
            }
        }

        if let shiftLabel = cap.shiftLabel {
            let shiftFont = UIFont.systemFont(ofSize: 9.5, weight: .medium)
            let shiftAttrs: [NSAttributedString.Key: Any] = [.font: shiftFont, .foregroundColor: secondaryColor]
            let shiftNS = shiftLabel as NSString
            let shiftSize = shiftNS.size(withAttributes: shiftAttrs)
            shiftNS.draw(
                at: CGPoint(x: frame.minX + 5.5, y: frame.minY + 3.5),
                withAttributes: shiftAttrs
            )

            let mainFont = UIFont.systemFont(ofSize: 14.0, weight: .medium)
            let mainAttrs: [NSAttributedString.Key: Any] = [.font: mainFont, .foregroundColor: primaryColor]
            let mainNS = cap.label as NSString
            let mainSize = mainNS.size(withAttributes: mainAttrs)
            let mainY = max(frame.minY + shiftSize.height + 1, frame.maxY - mainSize.height - 4.5)
            mainNS.draw(
                at: CGPoint(x: frame.midX - mainSize.width * 0.5 + 2, y: mainY),
                withAttributes: mainAttrs
            )
            return
        }

        guard !cap.label.isEmpty else { return }
        let fontSize: CGFloat
        if slot.isCompactHeight {
            fontSize = 10.5
        } else if cap.role == .character {
            fontSize = 15.0
        } else {
            fontSize = 11.5
        }
        let weight: UIFont.Weight = cap.role == .character ? .medium : .semibold
        drawCenteredText(cap.label, in: frame, font: .systemFont(ofSize: fontSize, weight: weight), color: primaryColor)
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
