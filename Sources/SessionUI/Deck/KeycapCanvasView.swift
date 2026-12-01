import UIKit

/// 3D hardware keycap renderer supporting both 5-row 65% physical layout and 4-row compact phone layout,
/// with genuine trapezoidal mechanical keycaps, ThinkPad smile-curved dish caps + textured TrackPoint,
/// CNC recessed chiclet islands, and physical press-down travel.
@MainActor
final class KeycapCanvasView: UIView {
    private struct KeySlot {
        let cap: KeyCap
        let frame: CGRect
    }

    private final class KeycapLoupeView: UIView {
        private let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.44
            layer.shadowRadius = 7
            layer.shadowOffset = CGSize(width: 0, height: 3)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.72
            addSubview(label)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = bounds.insetBy(dx: 3, dy: 2)
        }

        func configure(
            text: String,
            fill: UIColor,
            border: UIColor,
            textColor: UIColor,
            font: UIFont,
            cornerRadius: CGFloat
        ) {
            backgroundColor = fill
            layer.cornerRadius = cornerRadius
            layer.cornerCurve = .continuous
            layer.borderWidth = 0.9
            layer.borderColor = border.cgColor
            label.text = text
            label.font = font
            label.textColor = textColor
        }
    }

    private var currentOS: RemoteKeyboardOS = .windows
    private var densityMode: KeyboardDensityMode = .full65
    private var compactLayer: CompactKeyboardLayer = .alpha
    private var rows: [KeyboardRow] = []
    private var slots: [KeySlot] = []
    private var pressedKeyIDs: Set<String> = []
    private var modifierPhases: [ModifierKey: ModifierPhase] = [:]
    private var capsLockOn: Bool = false
    private var loupeViews: [KeycapLoupeView] = []

    private var isShiftActive: Bool {
        (modifierPhases[.shift] ?? .off).isActive
    }

    private var isFnActive: Bool {
        (modifierPhases[.fn] ?? .off).isActive
    }

    private let keyGap: CGFloat = 3.8
    private let rowGap: CGFloat = 4.6
    private let edgeInsetH: CGFloat = 6.0
    private let edgeInsetV: CGFloat = 5.0

    private var theme: DeckTheme = DeckTheme.preset(for: .modernDark)

    func applyTheme(_ next: DeckTheme) {
        guard theme.id != next.id else { return }
        theme = next
        setNeedsDisplay()
        refreshLoupeOverlays()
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
        modifierPhases: [ModifierKey: ModifierPhase],
        capsLockOn: Bool
    ) {
        self.currentOS = osKind
        self.densityMode = densityMode
        self.compactLayer = compactLayer
        self.rows = rows
        self.modifierPhases = modifierPhases
        self.capsLockOn = capsLockOn
        recomputeSlots()
        setNeedsDisplay()
        refreshLoupeOverlays()
    }

    func sync(
        osKind: RemoteKeyboardOS,
        densityMode: KeyboardDensityMode,
        compactLayer: CompactKeyboardLayer,
        rows: [KeyboardRow],
        modifierPhases: [ModifierKey: ModifierPhase],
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
        if self.capsLockOn != capsLockOn {
            self.capsLockOn = capsLockOn
            needsRedraw = true
        }
        if layoutChanged {
            recomputeSlots()
        }
        if needsRedraw {
            setNeedsDisplay()
            refreshLoupeOverlays()
        }
        return layoutChanged
    }

    func updateModifierState(
        modifierPhases: [ModifierKey: ModifierPhase],
        capsLockOn: Bool
    ) {
        self.modifierPhases = modifierPhases
        self.capsLockOn = capsLockOn
        setNeedsDisplay()
        refreshLoupeOverlays()
    }

    func setKeyPressed(_ keyID: String, pressed: Bool) {
        if pressed {
            if pressedKeyIDs.insert(keyID).inserted {
                setNeedsDisplay()
                refreshLoupeOverlays()
            }
        } else {
            if pressedKeyIDs.remove(keyID) != nil {
                setNeedsDisplay()
                refreshLoupeOverlays()
            }
        }
    }

    func clearAllPressedKeys() {
        guard !pressedKeyIDs.isEmpty else { return }
        pressedKeyIDs.removeAll()
        setNeedsDisplay()
        refreshLoupeOverlays()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        recomputeSlots()
        setNeedsDisplay()
        refreshLoupeOverlays()
    }

    func cap(at point: CGPoint) -> KeyCap? {
        if let direct = slots.first(where: { $0.frame.contains(point) }) {
            return direct.cap
        }
        var best: KeySlot?
        var bestDist = CGFloat(InteractionTuning.Trackpad.keyHitSlopRadius)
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

        let activeKeyGap: CGFloat = (densityMode == .compactPhone) ? 5.5 : keyGap
        let activeRowGap: CGFloat = (densityMode == .compactPhone) ? 9.5 : rowGap
        let activeInsetH: CGFloat = (densityMode == .compactPhone) ? 6.0 : edgeInsetH
        let activeInsetV: CGFloat = (densityMode == .compactPhone) ? 6.0 : edgeInsetV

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

    // MARK: - Main Draw Pass

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 20, bounds.height > 20 else { return }

        drawRecessedKeywell(in: ctx)

        if densityMode == .compactPhone {
            drawCompactKeyboard(in: ctx)
        } else {
            drawFull65Keyboard(in: ctx)
        }
    }

    private func drawRecessedKeywell(in ctx: CGContext) {
        let wellRect = bounds.insetBy(dx: 2.0, dy: 1.5)
        let wellRadius: CGFloat = (theme.keycapGeometry == .steppedTrapezoid) ? 7.0 : 9.0
        let wellPath = UIBezierPath(roundedRect: wellRect, cornerRadius: wellRadius)

        ctx.saveGState()
        theme.keywellFill.uiColor.setFill()
        wellPath.fill()

        // Inner top shadow inside the CNC/molded keywell recess
        ctx.addPath(wellPath.cgPath)
        ctx.clip()
        let shadowColors = [
            UIColor.black.withAlphaComponent(0.45).cgColor,
            UIColor.clear.cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shadowColors, locations: [0.0, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: wellRect.midX, y: wellRect.minY),
                end: CGPoint(x: wellRect.midX, y: wellRect.minY + 7.0),
                options: []
            )
        }
        ctx.restoreGState()

        // Crisp chamfered outer lip
        theme.keywellBorder.uiColor.setStroke()
        wellPath.lineWidth = 1.0
        wellPath.stroke()
    }

    // MARK: - Full 65% Hardware Keyboard

    private func drawFull65Keyboard(in ctx: CGContext) {
        let shiftOn = isShiftActive

        for slot in slots {
            let cap = slot.cap
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: ModifierPhase = cap.modifier.flatMap { modifierPhases[$0] } ?? .off
            let colors = resolveKeyColors(for: cap, isPressed: isPressed, modPhase: modPhase)

            let faceRect = draw3DKeycap(
                in: ctx,
                frame: slot.frame,
                baseFill: colors.fill,
                isPressed: isPressed,
                isLockedOrHolding: (modPhase == .holding || modPhase == .locked),
                isSmileEnter: (theme.keycapGeometry == .thinkPadSmile && cap.key == .enter)
            )

            if modPhase == .locked {
                drawLockBadge(in: faceRect, tint: colors.text)
            }

            if cap.role == .capsLock {
                let dotRect = CGRect(x: faceRect.minX + 5.0, y: faceRect.minY + 4.0, width: 4.5, height: 4.5)
                let dotColor = capsLockOn
                    ? UIColor(red: 0.24, green: 0.94, blue: 0.36, alpha: 1.0)
                    : colors.text.withAlphaComponent(0.22)
                dotColor.setFill()
                UIBezierPath(ovalIn: dotRect).fill()
            }

            drawLegend(
                for: cap,
                in: faceRect,
                textColor: colors.text,
                isHighlighted: isPressed || modPhase.isActive || colors.isAccent,
                shiftActive: shiftOn
            )
        }

        if theme.showsTrackPointNub {
            drawTexturedTrackPointNub(in: ctx)
        }
    }

    // MARK: - Unclipped Fingertip Keycap Loupe Overlays

    private func refreshLoupeOverlays() {
        guard bounds.width > 20, bounds.height > 20, !pressedKeyIDs.isEmpty else {
            for view in loupeViews { view.isHidden = true }
            return
        }

        let shiftOn = isShiftActive
        let isCompact = (densityMode == .compactPhone)
        var specs: [(frame: CGRect, text: String, fill: UIColor, textColor: UIColor, fontSize: CGFloat)] = []

        for slot in slots {
            let cap = slot.cap
            guard pressedKeyIDs.contains(cap.id),
                  cap.role == .character,
                  cap.key != .space,
                  cap.id != "k-ios-space",
                  !cap.label.isEmpty
            else { continue }

            let modPhase: ModifierPhase = cap.modifier.flatMap { modifierPhases[$0] } ?? .off
            let colors = resolveKeyColors(for: cap, isPressed: true, modPhase: modPhase)

            let preview: String
            if !isCompact, isFnActive, let fnLabel = cap.fnLabel {
                preview = fnLabel
            } else if !isCompact, shiftOn, let shiftLabel = cap.shiftLabel {
                preview = shiftLabel
            } else if cap.isSingleASCIILetter {
                preview = (shiftOn != capsLockOn) ? cap.label.uppercased() : cap.label.lowercased()
            } else {
                preview = cap.label
            }

            let f = slot.frame
            let bubbleW: CGFloat = isCompact ? max(f.width + 14, 44) : max(f.width + 10, 34)
            let bubbleH: CGFloat = isCompact ? max(f.height + 6, 42) : 34
            let x = max(2, min(bounds.width - bubbleW - 2, f.midX - bubbleW * 0.5))
            // Allow overflowing cleanly into the top toolbar area above row 0 without leaving the lower deck.
            let y = max(-34, f.minY - bubbleH - 4)
            let fontSize: CGFloat = isCompact ? 26.0 : ((preview.count > 1) ? 14.5 : 20.5)
            specs.append((
                frame: CGRect(x: x, y: y, width: bubbleW, height: bubbleH),
                text: preview,
                fill: colors.fill.adjustedBrightness(by: 0.10),
                textColor: colors.text,
                fontSize: fontSize
            ))
        }

        while loupeViews.count < specs.count {
            let v = KeycapLoupeView()
            addSubview(v)
            loupeViews.append(v)
        }

        let radius = max(6.0, theme.keyCornerRadius + 1.2)
        let border = theme.keyBevelHighlight.uiColor
        for (idx, view) in loupeViews.enumerated() {
            if idx < specs.count {
                let s = specs[idx]
                view.frame = s.frame
                view.configure(
                    text: s.text,
                    fill: s.fill,
                    border: border,
                    textColor: s.textColor,
                    font: legendFont(size: s.fontSize, weight: .semibold),
                    cornerRadius: radius
                )
                view.isHidden = false
                bringSubviewToFront(view)
            } else {
                view.isHidden = true
            }
        }
    }

    // MARK: - Compact 4-Row Phone Keyboard (Themed 3D Hardware Keycaps)

    private func drawCompactKeyboard(in ctx: CGContext) {
        let shiftOn = isShiftActive

        for slot in slots {
            let cap = slot.cap
            let isPressed = pressedKeyIDs.contains(cap.id)
            let modPhase: ModifierPhase = cap.modifier.flatMap { modifierPhases[$0] } ?? .off
            let isShiftKey = (cap.modifier == .shift)
            let isCharKey = (cap.role == .character)
            let colors = resolveKeyColors(for: cap, isPressed: isPressed, modPhase: modPhase)

            let faceRect = draw3DKeycap(
                in: ctx,
                frame: slot.frame,
                baseFill: colors.fill,
                isPressed: isPressed,
                isLockedOrHolding: (modPhase == .holding || modPhase == .locked),
                isSmileEnter: (theme.keycapGeometry == .thinkPadSmile && cap.key == .enter)
            )

            if modPhase == .locked {
                drawLockBadge(in: faceRect, tint: colors.text)
            }

            if let sym = cap.symbolName {
                let activeSym = (isShiftKey && modPhase.isActive) ? "shift.fill" : sym
                let config = UIImage.SymbolConfiguration(pointSize: 16.5, weight: .medium)
                if let img = UIImage(systemName: activeSym, withConfiguration: config)?
                    .withTintColor(colors.text, renderingMode: .alwaysOriginal)
                {
                    let sz = img.size
                    img.draw(in: CGRect(
                        x: faceRect.midX - sz.width * 0.5,
                        y: faceRect.midY - sz.height * 0.5,
                        width: sz.width,
                        height: sz.height
                    ))
                }
            } else if cap.isSingleASCIILetter {
                let uppercase = (shiftOn != capsLockOn)
                let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
                if theme.showsWubiRadicals, let wubi = Self.wubiRadical(for: cap.label) {
                    drawCenteredText(display, in: faceRect.offsetBy(dx: -3.5, dy: -2.0), font: legendFont(size: 18.0, weight: .semibold), color: colors.text)
                    drawBottomRightSubText(wubi, in: faceRect, fontSize: 9.0, color: UIColor(red: 0.08, green: 0.30, blue: 0.68, alpha: 0.88))
                } else {
                    drawCenteredText(display, in: faceRect, font: legendFont(size: 20.5, weight: .medium), color: colors.text)
                }
            } else if cap.id == "k-ios-space" {
                drawCenteredText(
                    L10n.t(zh: "空格", en: "space", ja: "スペース", ko: "스페이스"),
                    in: faceRect,
                    font: legendFont(size: 13.5, weight: .medium),
                    color: colors.text.withAlphaComponent(0.86)
                )
            } else if cap.id == "k-ios-return" {
                drawCenteredText(
                    L10n.t(zh: "换行", en: "return", ja: "改行", ko: "줄바꿈"),
                    in: faceRect,
                    font: legendFont(size: 13.5, weight: .semibold),
                    color: colors.text
                )
            } else {
                let fontSize: CGFloat = isCharKey ? 19.5 : 14.0
                drawCenteredText(cap.label, in: faceRect, font: legendFont(size: fontSize, weight: .medium), color: colors.text)
            }
        }

        if theme.showsTrackPointNub {
            drawTexturedTrackPointNub(in: ctx)
        }
    }

    // MARK: - 3D Physical Keycap Sculpting

    private func resolveKeyColors(
        for cap: KeyCap,
        isPressed: Bool,
        modPhase: ModifierPhase
    ) -> (fill: UIColor, text: UIColor, isAccent: Bool) {
        let isCharKey = (cap.role == .character)

        if cap.role == .fnToggle {
            if modPhase == .holding || modPhase == .locked {
                return (theme.keyFnHoldingFill.uiColor, theme.keyActiveText.uiColor, true)
            } else if modPhase == .latched {
                return (theme.keyFnLatchedFill.uiColor, theme.keyActiveText.uiColor, true)
            }
        }

        if modPhase == .holding || modPhase == .locked {
            return (theme.keyHoldingFill.uiColor, theme.keyActiveText.uiColor, true)
        }
        if modPhase == .latched {
            return (theme.keyLatchedFill.uiColor, theme.keyActiveText.uiColor, true)
        }

        // Signature machine accent keys (ThinkPad Cobalt Blue Enter; Subor Wine-Red Esc/Enter/Backspace)
        let isSignatureAccent: Bool = switch theme.id {
        case .thinkPadClassic:
            cap.key == .enter
        case .suborSB2000:
            cap.key == .enter || cap.key == .escape
        default:
            false
        }

        if isSignatureAccent, let accentFill = theme.accentKeyFill?.uiColor {
            let fill = isPressed ? accentFill.adjustedBrightness(by: -0.14) : accentFill
            let text = theme.accentKeyText?.uiColor ?? theme.keyActiveText.uiColor
            return (fill, text, true)
        }

        if isPressed {
            let base = isCharKey ? theme.charKeyFill.uiColor : theme.specialKeyFill.uiColor
            let fill = (theme.keycapGeometry == .steppedTrapezoid)
                ? base.adjustedBrightness(by: -0.10)
                : theme.pressedKeyFill.uiColor
            return (fill, isCharKey ? theme.keyPrimaryText.uiColor : theme.keySpecialText.uiColor, false)
        }

        let fill = isCharKey ? theme.charKeyFill.uiColor : theme.specialKeyFill.uiColor
        let text = isCharKey ? theme.keyPrimaryText.uiColor : theme.keySpecialText.uiColor
        return (fill, text, false)
    }

    /// Draws the 3D keycap and returns the inset top-surface rect where legends should be drawn.
    @discardableResult
    private func draw3DKeycap(
        in ctx: CGContext,
        frame: CGRect,
        baseFill: UIColor,
        isPressed: Bool,
        isLockedOrHolding: Bool,
        isSmileEnter: Bool
    ) -> CGRect {
        switch theme.keycapGeometry {
        case .steppedTrapezoid:
            return drawSteppedTrapezoidKeycap(
                in: ctx,
                frame: frame,
                baseFill: baseFill,
                isPressed: isPressed,
                isLockedOrHolding: isLockedOrHolding
            )
        case .thinkPadSmile:
            return drawThinkPadSmileKeycap(
                in: ctx,
                frame: frame,
                baseFill: baseFill,
                isPressed: isPressed,
                isLockedOrHolding: isLockedOrHolding,
                isCobaltEnter: isSmileEnter
            )
        case .sculptedChiclet:
            return drawSculptedChicletKeycap(
                in: ctx,
                frame: frame,
                baseFill: baseFill,
                isPressed: isPressed,
                isLockedOrHolding: isLockedOrHolding
            )
        }
    }

    /// Genuine 4-slope 3D mechanical trapezoid keycap (Subor SB-2000 / IBM Model M / Macintosh 1984).
    private func drawSteppedTrapezoidKeycap(
        in ctx: CGContext,
        frame: CGRect,
        baseFill: UIColor,
        isPressed: Bool,
        isLockedOrHolding: Bool
    ) -> CGRect {
        let radius = theme.keyCornerRadius
        let travel: CGFloat = isPressed ? theme.keyPressTravel : 0.0
        let shadowDrop: CGFloat = isPressed ? 0.5 : 2.2

        // 1. Deep base drop shadow on keywell switch plate
        let shadowRect = frame.offsetBy(dx: 0.4, dy: shadowDrop)
        UIColor.black.withAlphaComponent(isPressed ? 0.30 : 0.48).setFill()
        UIBezierPath(roundedRect: shadowRect, cornerRadius: radius + 0.5).fill()

        // 2. Outer flared skirt base
        let baseRect = frame.offsetBy(dx: 0, dy: travel * 0.45)
        let basePath = UIBezierPath(roundedRect: baseRect, cornerRadius: radius)

        // Compute sculpted inset top cap face (shifts down when pressed)
        let sideInset: CGFloat = min(3.4, baseRect.width * 0.11)
        let topInset: CGFloat = isPressed ? 2.4 : 1.6
        let bottomInset: CGFloat = isPressed ? 2.2 : 4.6
        let topFace = CGRect(
            x: baseRect.minX + sideInset,
            y: baseRect.minY + topInset + travel * 0.35,
            width: max(8, baseRect.width - sideInset * 2),
            height: max(8, baseRect.height - topInset - bottomInset)
        )

        ctx.saveGState()
        ctx.addPath(basePath.cgPath)
        ctx.clip()

        // Base fill
        baseFill.adjustedBrightness(by: -0.14).setFill()
        ctx.fill(baseRect)

        // 4-face trapezoidal 3D skirt polygons (Top light, Left mid-light, Right mid-dark, Bottom deep shadow)
        let tl = CGPoint(x: baseRect.minX, y: baseRect.minY)
        let tr = CGPoint(x: baseRect.maxX, y: baseRect.minY)
        let br = CGPoint(x: baseRect.maxX, y: baseRect.maxY)
        let bl = CGPoint(x: baseRect.minX, y: baseRect.maxY)

        let ftl = CGPoint(x: topFace.minX, y: topFace.minY)
        let ftr = CGPoint(x: topFace.maxX, y: topFace.minY)
        let fbr = CGPoint(x: topFace.maxX, y: topFace.maxY)
        let fbl = CGPoint(x: topFace.minX, y: topFace.maxY)

        // Top bevel slope (catches overhead light)
        fillQuad(in: ctx, p1: tl, p2: tr, p3: ftr, p4: ftl, color: baseFill.adjustedBrightness(by: 0.14))
        // Left bevel slope
        fillQuad(in: ctx, p1: tl, p2: ftl, p3: fbl, p4: bl, color: baseFill.adjustedBrightness(by: 0.04))
        // Right bevel slope (in shadow)
        fillQuad(in: ctx, p1: tr, p2: br, p3: fbr, p4: ftr, color: baseFill.adjustedBrightness(by: -0.16))
        // Bottom thick mechanical wall (deepest shadow)
        fillQuad(in: ctx, p1: fbl, p2: fbr, p3: br, p4: bl, color: baseFill.adjustedBrightness(by: -0.28))

        ctx.restoreGState()

        // 3. Sculpted concave top keycap dish
        let topPath = UIBezierPath(roundedRect: topFace, cornerRadius: max(2.2, radius - 1.2))
        ctx.saveGState()
        ctx.addPath(topPath.cgPath)
        ctx.clip()

        let dishColors = [
            baseFill.adjustedBrightness(by: isPressed ? -0.04 : 0.05).cgColor,
            baseFill.cgColor,
            baseFill.adjustedBrightness(by: isPressed ? 0.02 : 0.09).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: dishColors, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: topFace.midX, y: topFace.minY),
                end: CGPoint(x: topFace.midX, y: topFace.maxY),
                options: []
            )
        }
        ctx.restoreGState()

        // Specular rim around top dish
        theme.keyBevelHighlight.uiColor.withAlphaComponent(isPressed ? 0.25 : 0.60).setStroke()
        topPath.lineWidth = 0.7
        topPath.stroke()

        // Crisp outer base border or holding/locked glow ring
        if isLockedOrHolding {
            theme.keyHoldingBorder.uiColor.setStroke()
            basePath.lineWidth = 1.6
        } else {
            theme.keyBorder.uiColor.setStroke()
            basePath.lineWidth = 0.75
        }
        basePath.stroke()

        return topFace
    }

    /// ThinkPad X220 smile-curved concave keycap with deep tactile dish & bottom lip.
    private func drawThinkPadSmileKeycap(
        in ctx: CGContext,
        frame: CGRect,
        baseFill: UIColor,
        isPressed: Bool,
        isLockedOrHolding: Bool,
        isCobaltEnter: Bool
    ) -> CGRect {
        let radius = theme.keyCornerRadius
        let travel: CGFloat = isPressed ? theme.keyPressTravel : 0.0

        // 1. Thick dark bottom mechanical housing
        let skirtRect = frame.offsetBy(dx: 0, dy: isPressed ? 0.4 : 1.9)
        let skirtPath = thinkPadSmilePath(in: skirtRect, cornerRadius: radius)
        UIColor.black.withAlphaComponent(isPressed ? 0.42 : 0.72).setFill()
        skirtPath.fill()

        // 2. Sculpted cap body shifting down on press
        let capRect = CGRect(
            x: frame.minX,
            y: frame.minY + travel,
            width: frame.width,
            height: max(8, frame.height - (isPressed ? 0.6 : 1.6))
        )
        let capPath = thinkPadSmilePath(in: capRect, cornerRadius: radius)

        ctx.saveGState()
        ctx.addPath(capPath.cgPath)
        ctx.clip()

        // Cylindrical concave dish shading (darker center trough, lighter top & curved bottom lip)
        let dishColors = [
            baseFill.adjustedBrightness(by: isPressed ? -0.02 : 0.08).cgColor,
            baseFill.adjustedBrightness(by: isPressed ? -0.06 : -0.03).cgColor,
            baseFill.adjustedBrightness(by: isPressed ? 0.0 : 0.06).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: dishColors, locations: [0.0, 0.48, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: capRect.midX, y: capRect.minY),
                end: CGPoint(x: capRect.midX, y: capRect.maxY),
                options: []
            )
        }

        // Top specular rim
        theme.keyBevelHighlight.uiColor.withAlphaComponent(isCobaltEnter ? 0.35 : 0.16).setFill()
        ctx.fill(CGRect(x: capRect.minX, y: capRect.minY, width: capRect.width, height: 1.0))

        // Bottom curved lip rim shadow
        UIColor.black.withAlphaComponent(0.30).setFill()
        ctx.fill(CGRect(x: capRect.minX, y: capRect.maxY - 1.4, width: capRect.width, height: 1.4))
        ctx.restoreGState()

        if isLockedOrHolding {
            theme.keyHoldingBorder.uiColor.setStroke()
            capPath.lineWidth = 1.6
        } else {
            (isCobaltEnter ? UIColor.white.withAlphaComponent(0.24) : theme.keyBorder.uiColor).setStroke()
            capPath.lineWidth = 0.7
        }
        capPath.stroke()

        return capRect
    }

    /// Signature ThinkPad bottom smile curve path.
    private func thinkPadSmilePath(in rect: CGRect, cornerRadius: CGFloat) -> UIBezierPath {
        let r = min(cornerRadius, rect.width * 0.25, rect.height * 0.25)
        let smileDip: CGFloat = min(2.2, rect.height * 0.065)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), controlPoint: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r - smileDip))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.maxY - smileDip),
            controlPoint: CGPoint(x: rect.maxX, y: rect.maxY - smileDip)
        )
        // Subtle ergonomic smile arc across the bottom edge
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: rect.maxY - smileDip),
            controlPoint: CGPoint(x: rect.midX, y: rect.maxY + smileDip * 1.1)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - r - smileDip),
            controlPoint: CGPoint(x: rect.minX, y: rect.maxY - smileDip)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), controlPoint: CGPoint(x: rect.minX, y: rect.minY))
        path.close()
        return path
    }

    /// CNC sculpted anodized chiclet keycap (CNC Obsidian / Unibody MacBook Pro).
    private func drawSculptedChicletKeycap(
        in ctx: CGContext,
        frame: CGRect,
        baseFill: UIColor,
        isPressed: Bool,
        isLockedOrHolding: Bool
    ) -> CGRect {
        let radius = theme.keyCornerRadius
        let travel: CGFloat = isPressed ? theme.keyPressTravel : 0.0

        // 1. Dark recessed key socket + 3D bottom lip
        let skirtRect = frame.offsetBy(dx: 0, dy: isPressed ? 0.3 : 1.7)
        theme.keySkirtShadow.uiColor.withAlphaComponent(0.92).setFill()
        UIBezierPath(roundedRect: skirtRect, cornerRadius: radius).fill()

        // 2. Sculpted cap surface shifting down on press
        let capRect = CGRect(
            x: frame.minX,
            y: frame.minY + travel,
            width: frame.width,
            height: max(8, frame.height - (isPressed ? 0.4 : 1.4))
        )
        let capPath = UIBezierPath(roundedRect: capRect, cornerRadius: radius)

        ctx.saveGState()
        ctx.addPath(capPath.cgPath)
        ctx.clip()

        let gradColors = [
            baseFill.adjustedBrightness(by: isPressed ? -0.03 : 0.06).cgColor,
            baseFill.cgColor,
            baseFill.adjustedBrightness(by: isPressed ? 0.01 : -0.05).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors, locations: [0.0, 0.50, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: capRect.midX, y: capRect.minY),
                end: CGPoint(x: capRect.midX, y: capRect.maxY),
                options: []
            )
        }

        // Top chamfer highlight + bottom shadow lip
        if !isPressed {
            theme.keyBevelHighlight.uiColor.setFill()
            ctx.fill(CGRect(x: capRect.minX, y: capRect.minY, width: capRect.width, height: 1.0))
            UIColor.black.withAlphaComponent(0.28).setFill()
            ctx.fill(CGRect(x: capRect.minX, y: capRect.maxY - 1.2, width: capRect.width, height: 1.2))
        }
        ctx.restoreGState()

        if isLockedOrHolding {
            theme.keyHoldingBorder.uiColor.setStroke()
            capPath.lineWidth = 1.6
        } else {
            theme.keyBorder.uiColor.setStroke()
            capPath.lineWidth = 0.65
        }
        capPath.stroke()

        return capRect
    }

    /// Iconic oversized 3D ThinkPad TrackPoint red nub with recessed collar shadow & 7 rubber grip domes.
    private func drawTexturedTrackPointNub(in ctx: CGContext) {
        guard let gSlot = slots.first(where: { $0.cap.key == .g }),
              let hSlot = slots.first(where: { $0.cap.key == .h })
        else { return }

        let nubX = (gSlot.frame.maxX + hSlot.frame.minX) * 0.5
        let nubY = gSlot.frame.maxY + (densityMode == .compactPhone ? 2.5 : rowGap * 0.32)
        let r: CGFloat = 7.4
        let center = CGPoint(x: nubX, y: nubY)
        let nubRect = CGRect(x: nubX - r, y: nubY - r, width: r * 2, height: r * 2)

        ctx.saveGState()
        // Outer recessed rubber collar shadow
        UIColor.black.withAlphaComponent(0.78).setFill()
        UIBezierPath(ovalIn: nubRect.insetBy(dx: -1.8, dy: -1.8)).fill()

        // 3D spherical red rubber shading
        let nubPath = UIBezierPath(ovalIn: nubRect)
        ctx.addPath(nubPath.cgPath)
        ctx.clip()

        let colors = [
            UIColor(red: 1.0, green: 0.30, blue: 0.24, alpha: 1.0).cgColor,
            UIColor(red: 0.88, green: 0.11, blue: 0.08, alpha: 1.0).cgColor,
            UIColor(red: 0.52, green: 0.04, blue: 0.04, alpha: 1.0).cgColor
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.58, 1.0]) {
            ctx.drawRadialGradient(
                grad,
                startCenter: CGPoint(x: nubX - r * 0.32, y: nubY - r * 0.35),
                startRadius: 0.6,
                endCenter: center,
                endRadius: r,
                options: [.drawsAfterEndLocation]
            )
        }

        // 7 cat-tongue rubber grip micro-domes (center + 6 hex ring)
        let dotR: CGFloat = 0.95
        let ringR: CGFloat = 3.6
        var dotCenters = [center]
        for i in 0..<6 {
            let angle = CGFloat(i) * (.pi / 3.0) + (.pi / 6.0)
            dotCenters.append(CGPoint(x: nubX + cos(angle) * ringR, y: nubY + sin(angle) * ringR))
        }
        for pt in dotCenters {
            UIColor.black.withAlphaComponent(0.32).setFill()
            UIBezierPath(ovalIn: CGRect(x: pt.x - dotR + 0.3, y: pt.y - dotR + 0.4, width: dotR * 2, height: dotR * 2)).fill()
            UIColor(red: 1.0, green: 0.72, blue: 0.68, alpha: 0.75).setFill()
            UIBezierPath(ovalIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)).fill()
        }
        ctx.restoreGState()
    }

    private func fillQuad(in ctx: CGContext, p1: CGPoint, p2: CGPoint, p3: CGPoint, p4: CGPoint, color: UIColor) {
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: p2)
        ctx.addLine(to: p3)
        ctx.addLine(to: p4)
        ctx.closePath()
        color.setFill()
        ctx.fillPath()
    }

    private func drawLockBadge(in frame: CGRect, tint: UIColor) {
        let lockConfig = UIImage.SymbolConfiguration(pointSize: 7.5, weight: .bold)
        if let lockImg = UIImage(systemName: "lock.fill", withConfiguration: lockConfig)?
            .withTintColor(tint.withAlphaComponent(0.95), renderingMode: .alwaysOriginal)
        {
            let sz = lockImg.size
            let lockRect = CGRect(
                x: frame.maxX - sz.width - 3.5,
                y: frame.minY + 3.0,
                width: sz.width,
                height: sz.height
            )
            lockImg.draw(in: lockRect)
        }
    }

    // MARK: - Typography & Legend Drawing

    private func legendFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        switch theme.fontStyle {
        case .modernSans:
            return .systemFont(ofSize: size, weight: weight)
        case .industrialMono:
            return .monospacedSystemFont(ofSize: size, weight: weight)
        case .retroItalicSerif:
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            if let serifDesc = base.fontDescriptor.withDesign(.serif),
               let italicDesc = serifDesc.withSymbolicTraits([.traitItalic]) {
                return UIFont(descriptor: italicDesc, size: size)
            }
            return UIFont.italicSystemFont(ofSize: size)
        case .famicomBold:
            let base = UIFont.systemFont(ofSize: size, weight: .bold)
            if let rounded = base.fontDescriptor.withDesign(.rounded) {
                return UIFont(descriptor: rounded, size: size)
            }
            return base
        }
    }

    private func drawLegend(
        for cap: KeyCap,
        in frame: CGRect,
        textColor: UIColor,
        isHighlighted: Bool,
        shiftActive: Bool
    ) {
        let primaryColor = textColor
        let shiftSubColor = isHighlighted
            ? textColor.withAlphaComponent(0.84)
            : theme.keyShiftSubText.uiColor
        let fnAccentColor = theme.keyFnAccent.uiColor
        let fnSubColor = fnAccentColor.withAlphaComponent(isHighlighted ? 0.85 : 0.62)

        if isFnActive, let fnLabel = cap.fnLabel {
            drawCenteredText(
                fnLabel,
                in: frame,
                font: legendFont(size: 12.0, weight: .semibold),
                color: fnAccentColor
            )
            return
        }

        if cap.role == .fnToggle {
            let color = isFnActive ? theme.keyActiveText.uiColor : fnAccentColor
            drawCenteredText(cap.label, in: frame, font: legendFont(size: 11.5, weight: .semibold), color: color)
            return
        }

        if let sym = cap.symbolName {
            let hasFnSub = (cap.fnLabel != nil)
            if let fnLabel = cap.fnLabel {
                drawBottomRightSubText(fnLabel, in: frame, fontSize: 7.5, color: fnSubColor)
            }
            let pointSize: CGFloat = (cap.role == .navigation ? 12.5 : 13.8)
            let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            if let image = UIImage(systemName: sym, withConfiguration: config)?.withTintColor(primaryColor, renderingMode: .alwaysOriginal) {
                let sz = image.size
                let yOffset: CGFloat = hasFnSub ? -3.0 : 0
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

        if let shiftLabel = cap.shiftLabel {
            if shiftActive {
                let dimBaseColor = shiftSubColor.withAlphaComponent(0.45)
                let baseFont = legendFont(size: 9.0, weight: .medium)
                let baseAttrs: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: dimBaseColor]
                (cap.label as NSString).draw(
                    at: CGPoint(x: frame.minX + 4.5, y: frame.minY + 2.5),
                    withAttributes: baseAttrs
                )
                drawCenteredText(
                    shiftLabel,
                    in: frame.offsetBy(dx: 0, dy: 2.0),
                    font: legendFont(size: 15.5, weight: .semibold),
                    color: primaryColor
                )
            } else {
                let shiftFont = legendFont(size: 9.0, weight: .medium)
                let shiftAttrs: [NSAttributedString.Key: Any] = [.font: shiftFont, .foregroundColor: shiftSubColor]
                (shiftLabel as NSString).draw(
                    at: CGPoint(x: frame.minX + 4.5, y: frame.minY + 2.5),
                    withAttributes: shiftAttrs
                )

                if let fnLabel = cap.fnLabel {
                    drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.0, color: fnSubColor)
                }

                let mainYOffset: CGFloat = (cap.fnLabel != nil) ? 0.5 : 2.5
                drawCenteredText(
                    cap.label,
                    in: frame.offsetBy(dx: 0, dy: mainYOffset),
                    font: legendFont(size: 14.5, weight: .medium),
                    color: primaryColor
                )
            }
            return
        }

        if cap.isSingleASCIILetter {
            let uppercase = (shiftActive != capsLockOn)
            let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
            if theme.showsWubiRadicals, let wubi = Self.wubiRadical(for: cap.label) {
                let font = legendFont(size: 13.5, weight: .semibold)
                drawCenteredText(display, in: frame.offsetBy(dx: -3.0, dy: -2.5), font: font, color: primaryColor)
                drawBottomRightSubText(wubi, in: frame, fontSize: 8.5, color: UIColor(red: 0.08, green: 0.30, blue: 0.68, alpha: 0.90))
            } else {
                let font = legendFont(size: uppercase ? 15.5 : 15.0, weight: uppercase ? .semibold : .medium)
                drawCenteredText(display, in: frame, font: font, color: primaryColor)
            }
            return
        }

        guard !cap.label.isEmpty else { return }
        if let fnLabel = cap.fnLabel {
            drawBottomRightSubText(fnLabel, in: frame, fontSize: 8.0, color: fnSubColor)
            drawCenteredText(
                cap.label,
                in: frame.offsetBy(dx: 0, dy: -3.0),
                font: legendFont(size: 11.0, weight: .semibold),
                color: primaryColor
            )
            return
        }

        let fontSize: CGFloat = (cap.role == .character) ? 15.0 : 11.2
        let weight: UIFont.Weight = (cap.role == .character) ? .medium : .semibold
        drawCenteredText(cap.label, in: frame, font: legendFont(size: fontSize, weight: weight), color: primaryColor)
    }

    private static func wubiRadical(for label: String) -> String? {
        switch label.lowercased() {
        case "q": "金"
        case "w": "人"
        case "e": "月"
        case "r": "白"
        case "t": "禾"
        case "y": "言"
        case "u": "立"
        case "i": "水"
        case "o": "火"
        case "p": "之"
        case "a": "工"
        case "s": "木"
        case "d": "大"
        case "f": "土"
        case "g": "王"
        case "h": "目"
        case "j": "日"
        case "k": "口"
        case "l": "田"
        case "z": "键"
        case "x": "纟"
        case "c": "又"
        case "v": "女"
        case "b": "子"
        case "n": "已"
        case "m": "山"
        default: nil
        }
    }

    private func drawBottomRightSubText(_ text: String, in frame: CGRect, fontSize: CGFloat, color: UIColor) {
        let font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let ns = text as NSString
        let size = ns.size(withAttributes: attrs)
        let origin = CGPoint(
            x: max(frame.minX + 2.5, frame.maxX - size.width - 3.5),
            y: max(frame.minY + 2.5, frame.maxY - size.height - 2.0)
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

private extension UIColor {
    func adjustedBrightness(by delta: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return self }
        return UIColor(
            red: min(max(r + delta, 0), 1),
            green: min(max(g + delta, 0), 1),
            blue: min(max(b + delta, 0), 1),
            alpha: a
        )
    }
}
