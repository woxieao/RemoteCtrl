import SwiftUI

/// Unified lower input deck powering iPhone Duo's bottom screen and docked consoles across all postures.
/// - Caps the 5-row physical keyboard at its golden ergonomic height (235-256pt, ~46-48pt/row) so thumb
///   typing stays effortless on tall decks while giving the upper control & quick-shortcut zone generous breathing room.
/// - Morphs smoothly into a full-size laptop precision trackpad on glide/scroll/button-hold above the anchored L/R bar.
public struct LowerInputDeckView: View {
    public let session: RemoteSessionController
    public let allowCollapse: Bool
    public let onDisconnect: () -> Void

    public init(session: RemoteSessionController, allowCollapse: Bool, onDisconnect: @escaping () -> Void) {
        self.session = session
        self.allowCollapse = allowCollapse
        self.onDisconnect = onDisconnect
    }

    public var body: some View {
        GeometryReader { proxy in
            let totalH = proxy.size.height
            let isSpacious = totalH >= 375
            let topBarHeight: CGFloat = isSpacious ? 44 : 36
            let shortcutBarHeight: CGFloat = isSpacious ? 36 : 0
            let mouseBarHeight: CGFloat = isSpacious ? 46 : 38
            // Leave comfortable clearance above the bottom Home indicator so tapping L/R never rubs the bottom edge
            let bottomClearance: CGFloat = max(isSpacious ? 14 : 10, min(proxy.safeAreaInsets.bottom, 18))

            let chromeHeight = topBarHeight
                + (isSpacious ? shortcutBarHeight + 8 : 0)
                + (session.isGraphical ? mouseBarHeight + bottomClearance + 10 : bottomClearance)
            let freeSurfaceH = max(160, totalH - chromeHeight)
            // Golden ergonomic height for 5-row keyboard (~46-48pt per row); locked trackpad expands freely
            let goldenKeyboardH = min(256, freeSurfaceH)

            VStack(spacing: 0) {
                topControlBar(spacious: isSpacious)
                    .padding(.horizontal, isSpacious ? 10 : 8)
                    .frame(height: topBarHeight)

                switch session.deck.mode {
                case .unifiedDeck:
                    if isSpacious {
                        quickShortcutStrip
                            .frame(height: shortcutBarHeight)
                            .padding(.bottom, 6)
                    }

                    if isSpacious && !session.deck.isTrackpadLocked {
                        Spacer(minLength: 4)
                    }

                    VStack(spacing: isSpacious ? 8 : 5) {
                        UnifiedLaptopDeckSurface(
                            keyboard: session.keyboard,
                            pointer: session.pointer,
                            enableTrackpadMorph: session.isGraphical,
                            isTrackpadLocked: session.deck.isTrackpadLocked
                        )
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: (isSpacious && !session.deck.isTrackpadLocked) ? goldenKeyboardH : nil
                        )
                        .frame(
                            maxHeight: (isSpacious && !session.deck.isTrackpadLocked) ? goldenKeyboardH : .infinity
                        )

                        if session.isGraphical {
                            HardwareMouseButtonBar(pointer: session.pointer, compact: !isSpacious)
                                .frame(height: mouseBarHeight)
                                .clipShape(RoundedRectangle(cornerRadius: isSpacious ? 13 : 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: isSpacious ? 13 : 10, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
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
                            Label("切回统一键鼠", systemImage: "keyboard")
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
            .background(Color(red: 0.055, green: 0.06, blue: 0.075))
        }
    }

    // MARK: - Spacious Top Control Bar

    private func topControlBar(spacious: Bool) -> some View {
        let btnW: CGFloat = spacious ? 38 : 32
        let btnH: CGFloat = spacious ? 30 : 24
        let iconSize: CGFloat = spacious ? 14 : 12.5

        return HStack(spacing: spacious ? 8 : 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(session.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(session.keyboard.activeOS.displayTitle)
                    .font(spacious ? .caption.weight(.semibold) : .caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer()

            if session.isGraphical {
                topMicroButton(
                    symbol: "hand.draw",
                    active: session.pointer.dragLockEnabled,
                    label: "拖拽模式",
                    width: btnW,
                    height: btnH,
                    iconSize: iconSize
                ) {
                    session.pointer.toggleDragLock()
                }
            }

            // Unified controls: Unified Keyboard/Trackpad · Lock Pure Trackpad · System Keyboard
            HStack(spacing: spacious ? 5 : 3) {
                topMicroButton(
                    symbol: "keyboard",
                    active: session.deck.mode == .unifiedDeck && !session.deck.isTrackpadLocked,
                    label: "统一键鼠",
                    width: btnW,
                    height: btnH,
                    iconSize: iconSize
                ) {
                    session.deck.showUnifiedDeck(lockTrackpad: false)
                }

                if session.isGraphical {
                    topMicroButton(
                        symbol: "rectangle.and.hand.point.up.left",
                        active: session.deck.mode == .unifiedDeck && session.deck.isTrackpadLocked,
                        label: "锁定触控板",
                        width: btnW,
                        height: btnH,
                        iconSize: iconSize
                    ) {
                        session.deck.toggleTrackpadLock()
                    }
                }

                topMicroButton(
                    symbol: "globe",
                    active: session.deck.mode == .systemKeyboard,
                    label: "系统输入法",
                    width: btnW,
                    height: btnH,
                    iconSize: iconSize
                ) {
                    session.deck.toggleSystemKeyboard()
                }
            }

            if allowCollapse {
                topMicroButton(
                    symbol: "chevron.down",
                    active: false,
                    label: "收起底栏",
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
    }

    // MARK: - Quick OS Shortcut Strip (Shown on Spacious Decks >= 375pt)

    private var quickShortcutStrip: some View {
        let actions = session.keyboard.layout.makeQuickActions()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(actions) { action in
                    Button {
                        session.keyboard.triggerQuickAction(action)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: action.symbolName)
                                .font(.system(size: 12, weight: .medium))
                            Text(action.title)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(.white.opacity(0.84))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.white.opacity(0.075))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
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
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.78))
                .frame(width: width, height: height)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(active ? Color.accentColor : Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func moreMenu(width: CGFloat, height: CGFloat, iconSize: CGFloat) -> some View {
        Menu {
            if session.isGraphical {
                Picker("视口操作方式", selection: Binding(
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
                    Label("还原 100% 完整画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }

            Menu("键盘系统映射 (\(session.keyboard.activeOS.displayTitle))") {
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
                session.showDebugHUD.toggle()
            } label: {
                Label(session.showDebugHUD ? "隐藏诊断面板" : "显示诊断面板", systemImage: "ladybug")
            }

            Divider()

            Button(role: .destructive, action: onDisconnect) {
                Label("断开连接", systemImage: "xmark.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(.white.opacity(0.78))
                .frame(width: width, height: height)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}
