import SwiftUI

/// Lower input deck powering iPhone Duo's bottom screen and docked consoles.
/// - `.laptopDeck` (Default): 1:1 6-row physical laptop keyboard (top) + 100% full-width precision trackpad & L/R buttons (bottom).
/// - `.fullTrackpad`: 100% full-deck matte precision trackpad + physical L/R mouse buttons.
/// - `.systemKeyboard`: On-demand iOS / third-party (Sogou/Apple) keyboard with UIKit `inputAccessoryView` glued to its top edge.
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
            let topBarHeight: CGFloat = 34
            let availableHeight = max(120, proxy.size.height - topBarHeight)

            VStack(spacing: 0) {
                minimalTopBar
                    .padding(.horizontal, 8)
                    .frame(height: topBarHeight)

                switch session.deck.mode {
                case .laptopDeck:
                    if session.isGraphical {
                        let ratio: CGFloat = session.keyboard.density == .compact ? 0.57 : 0.59
                        let maxKBH: CGFloat = session.keyboard.density == .compact ? 228 : 242
                        let keyboardHeight = min(maxKBH, max(168, availableHeight * ratio))
                        VStack(spacing: 5) {
                            HardwareLaptopKeyboardView(keyboard: session.keyboard)
                                .frame(maxWidth: .infinity)
                                .frame(height: keyboardHeight)

                            HardwareTrackpadSurface(pointer: session.pointer, compact: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, 4)
                                .padding(.bottom, 4)
                        }
                    } else {
                        HardwareLaptopKeyboardView(keyboard: session.keyboard)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.bottom, 4)
                    }

                case .fullTrackpad:
                    HardwareTrackpadSurface(pointer: session.pointer, compact: false)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)

                case .systemKeyboard:
                    // Real iOS / Sogou keyboard + UIKit inputAccessoryView float cleanly above this canvas
                    VStack {
                        Spacer(minLength: 8)
                        Button {
                            session.deck.showLaptopDeck()
                        } label: {
                            Label("切回笔记本键鼠", systemImage: "keyboard")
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

    // MARK: - Minimal Top Control Bar

    private var minimalTopBar: some View {
        HStack(spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(session.isConnected ? Color.green : Color.orange)
                    .frame(width: 6, height: 6)
                Text(session.keyboard.activeOS.displayTitle)
                    .font(.caption2.weight(.semibold))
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
            }

            // Explicit 3-mode switcher: Laptop C-Deck / Full Trackpad / iOS System Keyboard
            HStack(spacing: 3) {
                topMicroButton(
                    symbol: "laptopcomputer",
                    active: session.deck.mode == .laptopDeck,
                    label: "笔记本键鼠"
                ) {
                    session.deck.showLaptopDeck()
                }

                if session.isGraphical {
                    topMicroButton(
                        symbol: "rectangle.and.hand.point.up.left",
                        active: session.deck.mode == .fullTrackpad,
                        label: "满屏触控板"
                    ) {
                        session.deck.showFullTrackpad()
                    }
                }

                topMicroButton(
                    symbol: "globe",
                    active: session.deck.mode == .systemKeyboard,
                    label: "系统输入法"
                ) {
                    session.deck.toggleSystemKeyboard()
                }
            }

            moreMenu
        }
    }

    private func topMicroButton(symbol: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.75))
                .frame(width: 32, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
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

                Button {
                    session.resetViewportOverview()
                } label: {
                    Label("还原 100% 完整画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                }
            }

            Picker("键盘布局", selection: Binding(
                get: { session.keyboard.density },
                set: { session.keyboard.setDensity($0) }
            )) {
                ForEach(KeyboardLayoutDensity.allCases) { density in
                    Text(density.displayTitle).tag(density)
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

            if allowCollapse {
                Button {
                    session.deck.showLaptopDeck()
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
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 32, height: 24)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }
}
