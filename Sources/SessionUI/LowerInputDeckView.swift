import SwiftUI
import UIKit

/// Unified lower input deck powering iPhone Duo's bottom screen and docked consoles across all postures.
/// - Single-row integrated top toolbar combining Alt+Tab interactive switch button, on-demand zero-popup Phone Paste,
///   65%/iOS keyboard toggle & Remote Quick Actions (left) | Divider | Trackpad Toggle · Drag Lock · IME · Collapse · More (right).
/// - Bottom realistic textless laptop mouse bar (`HardwareMouseButtonBar`) themed by `DeckThemeStore`.
public struct LowerInputDeckView: View {
    public let session: RemoteSessionController
    public let allowCollapse: Bool
    public let onDisconnect: () -> Void
    @State private var themeStore = DeckThemeStore.shared
    @State private var showInputGuide: Bool = false
    @State private var showFirstConnectOnboarding: Bool = false

    public init(session: RemoteSessionController, allowCollapse: Bool, onDisconnect: @escaping () -> Void) {
        self.session = session
        self.allowCollapse = allowCollapse
        self.onDisconnect = onDisconnect
    }

    public var body: some View {
        GeometryReader { proxy in
            let totalH = proxy.size.height
            let isSpacious = totalH >= 375
            let topBarHeight: CGFloat = isSpacious ? 44 : 38
            let mouseBarHeight: CGFloat = isSpacious ? 46 : 38
            let bottomClearance: CGFloat = max(isSpacious ? 14 : 10, min(proxy.safeAreaInsets.bottom, 18))

            let chromeHeight = topBarHeight + (session.isGraphical ? mouseBarHeight + bottomClearance + 10 : bottomClearance)
            let freeSurfaceH = max(160, totalH - chromeHeight)
            let goldenKeyboardH = min(256, freeSurfaceH)

            VStack(spacing: 0) {
                unifiedTopBar(spacious: isSpacious)
                    .padding(.horizontal, isSpacious ? 10 : 8)
                    .frame(height: topBarHeight)

                switch session.deck.mode {
                case .unifiedDeck:
                    if isSpacious && !session.deck.isTrackpadLocked {
                        Spacer(minLength: 6)
                    }

                    let theme = themeStore.current
                    VStack(spacing: isSpacious ? 8 : 5) {
                        UnifiedLaptopDeckSurface(
                            keyboard: session.keyboard,
                            pointer: session.pointer,
                            camera: session.camera,
                            enableTrackpadMorph: session.isGraphical,
                            isTrackpadLocked: session.deck.isTrackpadLocked,
                            theme: theme
                        )
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: (isSpacious && !session.deck.isTrackpadLocked) ? goldenKeyboardH : nil
                        )
                        .frame(
                            maxHeight: (isSpacious && !session.deck.isTrackpadLocked) ? goldenKeyboardH : .infinity
                        )

                        if session.isGraphical {
                            HardwareMouseButtonBar(
                                pointer: session.pointer,
                                isTrackpadMode: session.deck.isTrackpadLocked,
                                compact: !isSpacious,
                                theme: theme
                            ) {
                                session.deck.toggleTrackpadLock()
                            }
                            .frame(height: mouseBarHeight)
                            .clipShape(RoundedRectangle(cornerRadius: isSpacious ? 13 : 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: isSpacious ? 13 : 10, style: .continuous)
                                    .strokeBorder(theme.topBarDivider.swiftUIColor, lineWidth: 1)
                            )
                            .padding(.horizontal, 4)
                            .padding(.bottom, bottomClearance)
                        }
                    }

                case .systemKeyboard:
                    VStack {
                        Spacer(minLength: 8)
                        Button {
                            session.deck.showUnifiedDeck(lockTrackpad: false)
                        } label: {
                            Label(L10n.t(zh: "切回物理键盘", en: "Back to Keyboard", ja: "キーボードへ戻る", ko: "키보드로 돌아가기"), systemImage: "keyboard")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.10), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(themeStore.current.deckBackground.swiftUIColor)
            .overlay(alignment: .top) {
                if showFirstConnectOnboarding && session.isGraphical && session.deck.mode == .unifiedDeck {
                    DeckOnboardingOverlay {
                        withAnimation(.easeOut(duration: 0.2)) {
                            showFirstConnectOnboarding = false
                        }
                    }
                    .padding(.top, topBarHeight + 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .onChange(of: session.isConnected) { _, connected in
                if connected && session.isGraphical && !DeckOnboardingOverlay.hasSeen {
                    withAnimation(.easeOut(duration: 0.25)) {
                        showFirstConnectOnboarding = true
                    }
                }
            }
            .onChange(of: session.deck.isTrackpadLocked) { _, locked in
                if locked && showFirstConnectOnboarding {
                    DeckOnboardingOverlay.markSeen()
                    withAnimation(.easeOut(duration: 0.2)) {
                        showFirstConnectOnboarding = false
                    }
                }
            }
            .sheet(isPresented: $showInputGuide) {
                InputGuideSheet()
            }
        }
    }

    // MARK: - Single-Row Integrated Top Bar (Phone Paste + Remote Quick Actions | Divider | Local Controls)

    private func unifiedTopBar(spacious: Bool) -> some View {
        let btnW: CGFloat = spacious ? 36 : 32
        let btnH: CGFloat = spacious ? 30 : 26
        let iconSize: CGFloat = spacious ? 13.5 : 12.5
        let actions = session.keyboard.layout.makeQuickActions()
        let theme = themeStore.current
        let fg = theme.topBarForeground.swiftUIColor
        let pillBg = theme.topBarPillFill.swiftUIColor

        return HStack(spacing: spacious ? 8 : 6) {
            Circle()
                .fill(session.isConnected ? Color.green : Color.orange)
                .frame(width: 7, height: 7)

            if session.isGraphical {
                WindowSwitchShortcutButton(
                    keyboard: session.keyboard,
                    theme: theme,
                    spacious: spacious
                )
                .frame(width: spacious ? 76 : 66, height: btnH)
                .fixedSize(horizontal: true, vertical: false)
            }

            // Left: On-demand zero-popup Phone Paste (native SwiftUI PasteButton) + Remote quick actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if session.hasPendingLocalClipboardText && session.isConnected {
                        PasteButton(payloadType: String.self) { items in
                            let firstText = items.first
                            Task { @MainActor in
                                if let text = firstText {
                                    session.pasteFromLocalDevice(text)
                                }
                            }
                        }
                        .labelStyle(.titleAndIcon)
                        .controlSize(.mini)
                        .buttonBorderShape(.roundedRectangle(radius: 7))
                        .tint(.cyan)
                        .frame(height: btnH)
                    }

                    Button {
                        session.keyboard.toggleDensityMode()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: session.keyboard.densityMode == .compactPhone ? "keyboard" : "iphone")
                                .font(.system(size: spacious ? 11.0 : 10.5, weight: .semibold))
                            Text(session.keyboard.densityMode == .compactPhone ? "65%" : "iOS")
                                .font(.system(size: spacious ? 11.0 : 10.5, weight: .semibold))
                        }
                        .foregroundStyle(session.keyboard.densityMode == .compactPhone ? Color.white : fg)
                        .padding(.horizontal, spacious ? 9 : 7)
                        .frame(height: btnH)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(session.keyboard.densityMode == .compactPhone ? Color.accentColor : pillBg)
                        )
                    }
                    .buttonStyle(.plain)

                    ForEach(actions) { action in
                        Button {
                            session.keyboard.triggerQuickAction(action)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: action.symbolName)
                                    .font(.system(size: spacious ? 11.5 : 11, weight: .medium))
                                Text(action.title)
                                    .font(.system(size: spacious ? 11.5 : 11, weight: .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(fg)
                            .padding(.horizontal, spacious ? 10 : 8)
                            .frame(height: btnH)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(pillBg)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Crisp visual separator between remote actions and local controls
            Rectangle()
                .fill(theme.topBarDivider.swiftUIColor)
                .frame(width: 1, height: spacious ? 18 : 14)

            // Right: Streamlined local controls (Trackpad/Keyboard · Drag Lock · System IME · Collapse · More)
            HStack(spacing: spacious ? 5 : 4) {
                if session.isGraphical {
                    topMicroButton(
                        symbol: session.deck.isTrackpadLocked ? "keyboard" : "rectangle.and.hand.point.up.left",
                        active: session.deck.isTrackpadLocked,
                        label: L10n.t(zh: "切换触控板/键盘", en: "Toggle Trackpad / Keyboard"),
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.deck.toggleTrackpadLock()
                    }

                    topMicroButton(
                        symbol: "hand.draw",
                        active: session.pointer.dragLockEnabled,
                        label: L10n.t(zh: "拖拽模式", en: "Drag Lock"),
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.pointer.toggleDragLock()
                    }
                }

                topMicroButton(
                    symbol: "globe",
                    active: session.deck.mode == .systemKeyboard,
                    label: L10n.t(zh: "系统输入法", en: "System Keyboard"),
                    width: btnW,
                    height: btnH,
                    iconSize: iconSize
                ) {
                    session.deck.toggleSystemKeyboard()
                }

                if allowCollapse {
                    topMicroButton(
                        symbol: "chevron.down",
                        active: false,
                        label: L10n.t(zh: "收起底栏", en: "Collapse Deck"),
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.deck.showUnifiedDeck(lockTrackpad: false)
                        session.posture.setConsoleDrawerExpanded(false)
                    }
                }

                moreMenu(width: btnW, height: btnH, iconSize: iconSize)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func topMicroButton(
        symbol: String,
        active: Bool,
        label: String,
        width: CGFloat,
        height: CGFloat,
        iconSize: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        let theme = themeStore.current
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(active ? .white : theme.topBarForeground.swiftUIColor)
                .frame(width: width, height: height)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? Color.accentColor : theme.topBarPillFill.swiftUIColor)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func moreMenu(width: CGFloat, height: CGFloat, iconSize: CGFloat) -> some View {
        Menu {
            if session.isGraphical {
                Picker(L10n.t(zh: "视口操作方式", en: "Viewport Mode", ja: "ビューポート操作", ko: "뷰포트 모드"), selection: Binding(
                    get: { session.pointer.mode },
                    set: { session.pointer.setMode($0) }
                )) {
                    ForEach(PointerInputMode.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.systemImage).tag(mode)
                    }
                }

                Button {
                    session.resetViewportOverview()
                } label: {
                    Label(L10n.t(zh: "还原 100% 完整画面", en: "Reset 100% View", ja: "100% 表示に戻す", ko: "100% 화면으로 복원"), systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }

            Menu(L10n.t(
                zh: "笔记本皮肤 (\(themeStore.selectedID.displayName))",
                en: "Deck Skin (\(themeStore.selectedID.displayName))"
            )) {
                ForEach(DeckThemeID.allCases) { themeID in
                    Button {
                        themeStore.selectedID = themeID
                        HapticFeedback.modeSwitch()
                    } label: {
                        if themeStore.selectedID == themeID {
                            Label(themeID.displayName, systemImage: "checkmark")
                        } else {
                            Text(themeID.displayName)
                        }
                    }
                }
            }

            Menu(L10n.t(
                zh: "键盘样式 (\(session.keyboard.densityMode == .full65 ? "65% 物理" : "iPhone 极简"))",
                en: "Keyboard (\(session.keyboard.densityMode == .full65 ? "65% Full" : "iPhone Compact"))"
            )) {
                Button {
                    session.keyboard.setDensityMode(.full65)
                } label: {
                    if session.keyboard.densityMode == .full65 {
                        Label(L10n.t(zh: "65% 全功能物理键盘", en: "65% Full Physical Keyboard"), systemImage: "checkmark")
                    } else {
                        Text(L10n.t(zh: "65% 全功能物理键盘", en: "65% Full Physical Keyboard"))
                    }
                }
                Button {
                    session.keyboard.setDensityMode(.compactPhone)
                } label: {
                    if session.keyboard.densityMode == .compactPhone {
                        Label(L10n.t(zh: "iPhone 极简键盘（1:1 复刻）", en: "iPhone Compact Keyboard (1:1)"), systemImage: "checkmark")
                    } else {
                        Text(L10n.t(zh: "iPhone 极简键盘（1:1 复刻）", en: "iPhone Compact Keyboard (1:1)"))
                    }
                }
            }

            Menu("\(L10n.t(zh: "键盘系统映射", en: "Keyboard OS", ja: "キーボード配列", ko: "키보드 OS")) (\(session.keyboard.activeOS.displayTitle))") {
                ForEach(RemoteKeyboardOS.allCases) { os in
                    Button {
                        session.keyboard.setOS(os)
                    } label: {
                        if session.keyboard.activeOS == os {
                            Label(os.displayTitle, systemImage: "checkmark")
                        } else {
                            Text(os.displayTitle)
                        }
                    }
                }
            }

            Button {
                showInputGuide = true
            } label: {
                Label(L10n.t(zh: "键鼠与手势指南", en: "Keyboard & Trackpad Guide", ja: "操作ガイド", ko: "키보드 및 트랙패드 가이드"), systemImage: "questionmark.circle")
            }

            Button {
                session.showDebugHUD.toggle()
            } label: {
                Label(
                    session.showDebugHUD
                        ? L10n.t(zh: "隐藏诊断面板", en: "Hide Diagnostics", ja: "診断パネルを隠す", ko: "진단 패널 숨기기")
                        : L10n.t(zh: "显示诊断面板", en: "Show Diagnostics", ja: "診断パネルを表示", ko: "진단 패널 표시"),
                    systemImage: "ladybug"
                )
            }

            Divider()

            Button(role: .destructive, action: onDisconnect) {
                Label(L10n.t(zh: "断开连接", en: "Disconnect", ja: "切断", ko: "연결 끊기"), systemImage: "xmark.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(themeStore.current.topBarForeground.swiftUIColor)
                .frame(width: width, height: height)
                .background(themeStore.current.topBarPillFill.swiftUIColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

// MARK: - Interactive Alt+Tab / Cmd+Tab Shortcut Button (Tap=Quick Switch, Hold=Open Switcher + Slide/Upper-Screen Tap)

private struct WindowSwitchShortcutButton: UIViewRepresentable {
    let keyboard: KeyboardController
    let theme: DeckTheme
    let spacious: Bool

    func makeUIView(context: Context) -> WindowSwitchShortcutUIView {
        WindowSwitchShortcutUIView(keyboard: keyboard, theme: theme, spacious: spacious)
    }

    func updateUIView(_ uiView: WindowSwitchShortcutUIView, context: Context) {
        uiView.sync(
            isMacOS: keyboard.activeOS == .macOS,
            isActive: keyboard.isWindowSwitcherActive,
            theme: theme,
            spacious: spacious
        )
    }
}

@MainActor
private final class WindowSwitchShortcutUIView: UIView {
    private let keyboard: KeyboardController
    private var theme: DeckTheme
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let stack = UIStackView()

    private var activeTouchID: ObjectIdentifier?
    private var holdTask: Task<Void, Never>?
    private var isHoldingSwitcher: Bool = false
    private var lastStepX: CGFloat = 0
    private let stepStrideX: CGFloat = 36.0
    private let holdThresholdMs: Int = 220

    init(keyboard: KeyboardController, theme: DeckTheme, spacious: Bool) {
        self.keyboard = keyboard
        self.theme = theme
        super.init(frame: .zero)

        layer.cornerRadius = 7
        layer.cornerCurve = .continuous
        backgroundColor = theme.topBarPillFill.uiColor

        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        titleLabel.isUserInteractionEnabled = false

        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(iconView)
        stack.addArrangedSubview(titleLabel)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        sync(isMacOS: keyboard.activeOS == .macOS, isActive: false, theme: theme, spacious: spacious)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func sync(isMacOS: Bool, isActive: Bool, theme: DeckTheme, spacious: Bool) {
        self.theme = theme
        let highlighted = isActive || isHoldingSwitcher
        let symConfig = UIImage.SymbolConfiguration(pointSize: spacious ? 11.0 : 10.5, weight: .semibold)
        iconView.image = UIImage(systemName: "rectangle.stack", withConfiguration: symConfig)
        iconView.tintColor = highlighted ? .white : theme.keyFnAccent.uiColor

        titleLabel.text = isMacOS ? "⌘Tab" : "Alt+Tab"
        titleLabel.font = .systemFont(ofSize: spacious ? 11.0 : 10.0, weight: .semibold)
        titleLabel.textColor = highlighted ? .white : theme.topBarForeground.uiColor

        backgroundColor = highlighted
            ? theme.keyHoldingFill.uiColor
            : theme.topBarPillFill.uiColor
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouchID == nil, let touch = touches.first else { return }
        let id = ObjectIdentifier(touch)
        activeTouchID = id
        isHoldingSwitcher = false
        lastStepX = touch.location(in: self).x
        backgroundColor = theme.topBarPillFill.uiColor.withAlphaComponent(0.24)

        let delay = holdThresholdMs
        holdTask?.cancel()
        holdTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, let self, self.activeTouchID == id else { return }
            self.isHoldingSwitcher = true
            HapticFeedback.modeSwitch()
            self.keyboard.beginTrackpadWindowSwitch(forward: true)
            self.sync(isMacOS: self.keyboard.activeOS == .macOS, isActive: true, theme: self.theme, spacious: self.bounds.height >= 29)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isHoldingSwitcher,
              let id = activeTouchID,
              let touch = touches.first(where: { ObjectIdentifier($0) == id }) else { return }
        let x = touch.location(in: self).x
        var dx = x - lastStepX
        while abs(dx) >= stepStrideX {
            let forward = dx > 0
            keyboard.stepTrackpadWindowSwitch(forward: forward)
            HapticFeedback.keyTap()
            lastStepX += forward ? stepStrideX : -stepStrideX
            dx = x - lastStepX
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        finish(touches, cancelled: true)
    }

    private func finish(_ touches: Set<UITouch>, cancelled: Bool) {
        guard let id = activeTouchID,
              touches.contains(where: { ObjectIdentifier($0) == id }) else { return }
        activeTouchID = nil
        holdTask?.cancel()
        holdTask = nil

        if isHoldingSwitcher {
            isHoldingSwitcher = false
            keyboard.endTrackpadWindowSwitch()
        } else if !cancelled {
            HapticFeedback.keyTap()
            keyboard.triggerQuickWindowSwitch()
        }
        sync(isMacOS: keyboard.activeOS == .macOS, isActive: false, theme: theme, spacious: bounds.height >= 29)
    }
}
