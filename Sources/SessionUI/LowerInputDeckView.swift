import SwiftUI
import UIKit

/// Unified lower input deck powering iPhone Duo's bottom screen and docked consoles across all postures.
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
        let bridges = session.bridges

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

                switch session.deckMode {
                case .unifiedDeck:
                    if isSpacious && !session.isTrackpadLocked {
                        Spacer(minLength: 6)
                    }

                    let theme = themeStore.current
                    VStack(spacing: isSpacious ? 8 : 5) {
                        UnifiedLaptopDeckSurface(
                            keyboard: bridges.keyboard,
                            pointer: bridges.pointer,
                            camera: bridges.camera,
                            enableTrackpadMorph: session.isGraphical,
                            isTrackpadLocked: session.isTrackpadLocked,
                            theme: theme
                        )
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: (isSpacious && !session.isTrackpadLocked) ? goldenKeyboardH : nil
                        )
                        .frame(
                            maxHeight: (isSpacious && !session.isTrackpadLocked) ? goldenKeyboardH : .infinity
                        )

                        if session.isGraphical {
                            HardwareMouseButtonBar(
                                pointer: bridges.pointer,
                                isTrackpadMode: session.isTrackpadLocked,
                                compact: !isSpacious,
                                theme: theme
                            ) {
                                session.toggleTrackpad()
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
                            session.showKeyboardDeck()
                        } label: {
                            Label(
                                L10n.t(zh: "切回物理键盘", en: "Back to Keyboard", ja: "キーボードへ戻る", ko: "키보드로 돌아가기"),
                                systemImage: "keyboard"
                            )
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
                if showFirstConnectOnboarding && session.isGraphical && session.deckMode == .unifiedDeck {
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
            .onChange(of: session.isTrackpadLocked) { _, locked in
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

    // MARK: - Single-Row Integrated Top Bar

    private func unifiedTopBar(spacious: Bool) -> some View {
        let btnW: CGFloat = spacious ? 36 : 32
        let btnH: CGFloat = spacious ? 30 : 26
        let iconSize: CGFloat = spacious ? 13.5 : 12.5
        let actions = session.quickActions
        let theme = themeStore.current
        let fg = theme.topBarForeground.swiftUIColor
        let pillBg = theme.topBarPillFill.swiftUIColor

        return HStack(spacing: spacious ? 8 : 6) {
            Circle()
                .fill(session.isConnected ? Color.green : Color.orange)
                .frame(width: 7, height: 7)

            if session.isGraphical {
                WindowSwitchShortcutButton(
                    isMacOS: session.keyboardOS == .macOS,
                    isActive: session.isWindowSwitcherActive,
                    theme: theme,
                    spacious: spacious
                ) { shortcut in
                    session.performShortcut(shortcut)
                }
                .frame(width: spacious ? 76 : 66, height: btnH)
                .fixedSize(horizontal: true, vertical: false)
            }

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
                        session.toggleKeyboardDensityMode()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: session.keyboardDensityMode == .compactPhone ? "keyboard" : "iphone")
                                .font(.system(size: spacious ? 11.0 : 10.5, weight: .semibold))
                            Text(session.keyboardDensityMode == .compactPhone ? "65%" : "iOS")
                                .font(.system(size: spacious ? 11.0 : 10.5, weight: .semibold))
                        }
                        .foregroundStyle(session.keyboardDensityMode == .compactPhone ? Color.white : fg)
                        .padding(.horizontal, spacious ? 9 : 7)
                        .frame(height: btnH)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(session.keyboardDensityMode == .compactPhone ? Color.accentColor : pillBg)
                        )
                    }
                    .buttonStyle(.plain)

                    ForEach(actions) { action in
                        Button {
                            session.triggerQuickAction(action)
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

            Rectangle()
                .fill(theme.topBarDivider.swiftUIColor)
                .frame(width: 1, height: spacious ? 18 : 14)

            HStack(spacing: spacious ? 5 : 4) {
                if session.isGraphical {
                    topMicroButton(
                        symbol: session.isTrackpadLocked ? "keyboard" : "rectangle.and.hand.point.up.left",
                        active: session.isTrackpadLocked,
                        label: L10n.t(zh: "切换触控板/键盘", en: "Toggle Trackpad / Keyboard"),
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.toggleTrackpad()
                    }

                    topMicroButton(
                        symbol: "hand.draw",
                        active: session.isDragLockEnabled,
                        label: L10n.t(zh: "拖拽模式", en: "Drag Lock"),
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.toggleDragLock()
                    }
                }

                topMicroButton(
                    symbol: "globe",
                    active: session.deckMode == .systemKeyboard,
                    label: L10n.t(zh: "系统输入法", en: "System Keyboard"),
                    width: btnW,
                    height: btnH,
                    iconSize: iconSize
                ) {
                    session.toggleSystemKeyboard()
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
                        session.collapseDeck()
                    }
                }

                SessionMoreMenu(
                    session: session,
                    includesDeckAppearance: true,
                    showInputGuide: $showInputGuide,
                    onDisconnect: onDisconnect
                ) {
                    Image(systemName: "ellipsis")
                        .font(.system(size: iconSize, weight: .semibold))
                        .foregroundStyle(themeStore.current.topBarForeground.swiftUIColor)
                        .frame(width: btnW, height: btnH)
                        .background(themeStore.current.topBarPillFill.swiftUIColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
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
}

// MARK: - Interactive Alt+Tab / Cmd+Tab Shortcut Button

private struct WindowSwitchShortcutButton: UIViewRepresentable {
    let isMacOS: Bool
    let isActive: Bool
    let theme: DeckTheme
    let spacious: Bool
    let onPerformShortcut: @MainActor (RemoteShortcut) -> Void

    func makeUIView(context: Context) -> WindowSwitchShortcutUIView {
        WindowSwitchShortcutUIView(
            isMacOS: isMacOS,
            theme: theme,
            spacious: spacious,
            onPerformShortcut: onPerformShortcut
        )
    }

    func updateUIView(_ uiView: WindowSwitchShortcutUIView, context: Context) {
        uiView.onPerformShortcut = onPerformShortcut
        uiView.sync(
            isMacOS: isMacOS,
            isActive: isActive,
            theme: theme,
            spacious: spacious
        )
    }
}

@MainActor
private final class WindowSwitchShortcutUIView: UIView {
    private var isMacOS: Bool
    private var theme: DeckTheme
    var onPerformShortcut: @MainActor (RemoteShortcut) -> Void

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let stack = UIStackView()

    private var activeTouchID: ObjectIdentifier?
    private var holdTask: Task<Void, Never>?
    private var isHoldingSwitcher: Bool = false
    private var lastStepX: CGFloat = 0
    private let stepStrideX: CGFloat = CGFloat(InteractionTuning.Trackpad.topBarWindowSwitchStepX)
    private let holdThresholdMs: Int = InteractionTuning.Trackpad.topBarWindowSwitchHoldMs

    init(
        isMacOS: Bool,
        theme: DeckTheme,
        spacious: Bool,
        onPerformShortcut: @escaping @MainActor (RemoteShortcut) -> Void
    ) {
        self.isMacOS = isMacOS
        self.theme = theme
        self.onPerformShortcut = onPerformShortcut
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

        sync(isMacOS: isMacOS, isActive: false, theme: theme, spacious: spacious)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func sync(isMacOS: Bool, isActive: Bool, theme: DeckTheme, spacious: Bool) {
        self.isMacOS = isMacOS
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
            self.onPerformShortcut(.windowSwitchBegin(forward: true))
            self.sync(isMacOS: self.isMacOS, isActive: true, theme: self.theme, spacious: self.bounds.height >= 29)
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
            onPerformShortcut(.windowSwitchStep(forward: forward))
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
            onPerformShortcut(.windowSwitchEnd)
        } else if !cancelled {
            HapticFeedback.keyTap()
            onPerformShortcut(.quickWindowSwitch)
        }
        sync(isMacOS: isMacOS, isActive: false, theme: theme, spacious: bounds.height >= 29)
    }
}
