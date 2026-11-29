import SwiftUI

/// Less-is-More lower input deck powering iPhone Duo's second screen and docked consoles.
/// - Default (Trackpad mode): Full-screen matte laptop trackpad + tactile physical L/R buttons.
/// - Input (Keyboard mode): Authentic target-OS laptop keyboard + right-side companion trackpad on wide screens.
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
        VStack(spacing: 6) {
            minimalTopBar

            GeometryReader { proxy in
                let isWide = proxy.size.width >= 580

                if !session.isGraphical || session.deck.mode == .keyboard {
                    if session.isGraphical && isWide {
                        HStack(spacing: 8) {
                            VirtualLaptopKeyboardView(keyboard: session.keyboard, deck: session.deck)
                                .frame(width: proxy.size.width * 0.75)

                            companionTrackpadColumn
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VirtualLaptopKeyboardView(keyboard: session.keyboard, deck: session.deck)
                    }
                } else {
                    HardwareTrackpadSurface(pointer: session.pointer, compact: false)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .background(Color(red: 0.055, green: 0.06, blue: 0.075))
        .animation(.easeOut(duration: 0.18), value: session.deck.mode)
    }

    // MARK: - Minimal Top Micro-Bar (Only 3 Focused Actions)

    private var minimalTopBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(session.isConnected ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)
                Text(session.keyboard.activeOS.displayTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.65))
            }

            Spacer()

            if session.isGraphical {
                topMicroButton(
                    symbol: "hand.draw",
                    active: session.pointer.dragLockEnabled,
                    label: "拖拽模式"
                ) {
                    session.pointer.toggleDragLock()
                }

                topMicroButton(
                    symbol: session.deck.mode == .trackpad ? "keyboard" : "rectangle.and.hand.point.up.left",
                    active: session.deck.mode == .keyboard,
                    label: session.deck.mode == .trackpad ? "切换键盘" : "全屏触控板"
                ) {
                    session.deck.toggleMode()
                }
            }

            moreMenu
        }
        .frame(height: 28)
    }

    private var companionTrackpadColumn: some View {
        VStack(spacing: 6) {
            Button {
                session.deck.showTrackpad()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                    Text("全屏触控")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            HardwareTrackpadSurface(pointer: session.pointer, compact: true)
        }
    }

    private func topMicroButton(symbol: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.75))
                .frame(width: 34, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? Color.accentColor : Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var moreMenu: some View {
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

                Toggle("点击输入框自动切键盘", isOn: Binding(
                    get: { session.deck.autoSwitchOnTextInput },
                    set: { session.deck.autoSwitchOnTextInput = $0 }
                ))

                Button {
                    session.resetViewportOverview()
                } label: {
                    Label("还原 100% 完整画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }

            Menu("键盘系统布局 (\(session.keyboard.activeOS.displayTitle))") {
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

            if allowCollapse {
                Button {
                    session.posture.consoleDrawerExpanded = false
                    session.posture.setManualLaptopOverride(false)
                } label: {
                    Label("收起底栏", systemImage: "chevron.down")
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 34, height: 26)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}
