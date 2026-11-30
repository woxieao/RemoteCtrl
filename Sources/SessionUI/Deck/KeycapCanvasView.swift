import UIKit

/// Anodized hardware keycap renderer supporting both 5-row 65% physical layout and compact iOS phone layout.
@MainActor
final class KeycapCanvasView: UIView {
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
    private var modifierPhases: [ModifierKey: ModifierPhase] = [:]
    private var capsLockOn: Bool = false

    private var isShiftActive: Bool {
        (modifierPhases[.shift] ?? .off).isActive
    }

    private var isFnActive: Bool {
        (modifierPhases[.fn] ?? .off).isActive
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

    func clearAllPressedKeys() {
        guard !pressedKeyIDs.isEmpty else { return }
        pressedKeyIDs.removeAll()
        setNeedsDisplay()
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
            let modPhase: ModifierPhase = cap.modifier.flatMap { modifierPhases[$0] } ?? .off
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
            let modPhase: ModifierPhase = cap.modifier.flatMap { modifierPhases[$0] } ?? .off
            let isShiftKey = (cap.modifier == .shift)
            let isCharKey = (cap.role == .character)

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

        if isFnActive, let fnLabel = cap.fnLabel {
            drawCenteredText(
                fnLabel,
                in: frame,
                font: legendFont(size: 12.5, weight: .semibold),
                color: fnAccentColor
            )
            return
        }

        if cap.role == .fnToggle {
            let color = isFnActive ? theme.keyActiveText.uiColor : fnAccentColor
            drawCenteredText(cap.label, in: frame, font: legendFont(size: 12.5, weight: .semibold), color: color)
            return
        }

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

        if cap.isSingleASCIILetter {
            let uppercase = (shiftActive != capsLockOn)
            let display = uppercase ? cap.label.uppercased() : cap.label.lowercased()
            let font = legendFont(size: uppercase ? 16.5 : 16.0, weight: uppercase ? .semibold : .medium)
            drawCenteredText(display, in: frame, font: font, color: primaryColor)
            return
        }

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
