import SwiftUI

/// Unified lower input deck powering iPhone Duo's bottom screen and docked consoles across all postures.
/// - Single-row integrated top toolbar combining on-demand zero-popup Phone Paste (`PasteButton`) + Remote Quick Actions (left)
///   | Divider | Minimal Local Controls (Drag Lock · IME · Collapse · More) (right).
/// - Bottom ThinkPad-style 3-segment hardware bar: `L | [触控板 / 键盘] | R` for effortless one-thumb mode switching.
public struct LowerInputDeckView: View {
    public let session: RemoteSessionController
    public let allowCollapse: Bool
    public let onDisconnect: () -> Void
    @State private var showInputGuide: Bool = false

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
                            HardwareMouseButtonBar(
                                pointer: session.pointer,
                                isTrackpadMode: session.deck.isTrackpadLocked,
                                compact: !isSpacious
                            ) {
                                session.deck.toggleTrackpadLock()
                            }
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
                            Label("切回物理键盘", systemImage: "keyboard")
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

        return HStack(spacing: spacious ? 8 : 6) {
            Circle()
                .fill(session.isConnected ? Color.green : Color.orange)
                .frame(width: 7, height: 7)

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
                            .foregroundStyle(.white.opacity(0.84))
                            .padding(.horizontal, spacious ? 10 : 8)
                            .frame(height: btnH)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.07))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity)

            // Crisp visual separator between remote actions and local controls
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(width: 1, height: spacious ? 18 : 14)

            // Right: Streamlined local controls (Drag Lock · System IME · Collapse · More)
            HStack(spacing: spacious ? 5 : 4) {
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
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.78))
                .frame(width: width, height: height)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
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
                showInputGuide = true
            } label: {
                Label("键鼠与手势指南", systemImage: "questionmark.circle")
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
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}
