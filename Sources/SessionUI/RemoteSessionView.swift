import SwiftUI

/// Pure declarative layout container for an active remote session.
/// - Edge-to-edge full-screen rendering with `.ignoresSafeArea(.all)` + `.ignoresSafeArea(.keyboard)`
///   so summoning the native iOS/Sogou keyboard never shifts or squishes the upper desktop screen.
/// - Game-grade `.defersSystemGestures(on: .all)` so accidental edge swipes require 2 swipes to leave the app.
public struct RemoteSessionView: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    @State private var session: RemoteSessionController
    public let onClose: () -> Void

    public init(profile: HostProfile, credentials: ConnectionCredentials, onClose: @escaping () -> Void) {
        self._session = State(initialValue: RemoteSessionController(profile: profile, credentials: credentials))
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            // Invisible single bridge summoning the user's native iOS / third-party (Sogou/Apple) keyboard
            NativeKeyboardHost(
                isActive: session.deck.isNativeKeyboardActive,
                keyboard: session.keyboard,
                onDismissedBySystem: {
                    session.deck.handleNativeKeyboardDismissed()
                }
            )
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)

            GeometryReader { outerProxy in
                let regions = extractReservedRegions(from: outerProxy)
                let layout = session.posture.layoutProfile

                Group {
                    if layout.isConsoleDocked {
                        nonOverlappingSplitView(
                            containerSize: outerProxy.size,
                            divisions: regions.divisions,
                            layout: layout
                        )
                    } else {
                        fullScreenLayout(safeInsets: outerProxy.safeAreaInsets)
                    }
                }
                .onAppear {
                    session.posture.updateGeometry(
                        containerSize: outerProxy.size,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: regions.divisions,
                        occlusions: regions.occlusions
                    )
                    if !session.isGraphical {
                        session.deck.showKeyboard()
                    }
                }
                .onChange(of: outerProxy.size) { _, newSize in
                    session.posture.updateGeometry(
                        containerSize: newSize,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: regions.divisions,
                        occlusions: regions.occlusions
                    )
                }
                .onChange(of: regions.divisions) { _, newDivisions in
                    session.posture.updateGeometry(
                        containerSize: outerProxy.size,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: newDivisions,
                        occlusions: regions.occlusions
                    )
                }
            }
        }
        .ignoresSafeArea(.all)
        .ignoresSafeArea(.keyboard)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .defersSystemGestures(on: .all)
        .modifier(OptionalHingeObserverModifier(posture: session.posture))
        .onChange(of: session.posture.layoutProfile) { _, newProfile in
            session.focusEngine.setLaptopFoldedFocus(newProfile.isConsoleDocked)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.handleScenePhaseActive()
            }
        }
        .overlay(alignment: .top) {
            if session.showDebugHUD {
                DebugHUDView(
                    protocolKind: session.profile.protocolKind,
                    camera: session.camera,
                    focusEngine: session.focusEngine,
                    posture: session.posture,
                    fps: session.frameCoordinator.renderedFPS,
                    transportSummary: session.transportSummary,
                    showVisualOverlay: $session.showVisualOverlay
                )
                .padding(.top, 52)
                .padding(.horizontal, 12)
            }
        }
        .task {
            await session.startSessionLoop()
        }
        .task {
            await session.monitorNetworkPath()
        }
        .onDisappear {
            session.disconnect()
        }
    }

    // MARK: - Single-Screen Full-Bleed Layout (iPhone / Flat M4 iPad / Unfolded Duo)

    private func fullScreenLayout(safeInsets: EdgeInsets) -> some View {
        let kbHeight = session.deck.isNativeKeyboardActive ? session.posture.keyboardHeight : 0

        return ZStack {
            VStack(spacing: 0) {
                sessionViewportPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if session.deck.isNativeKeyboardActive {
                    OSKeyboardAccessoryRibbon(keyboard: session.keyboard) {
                        session.deck.showTrackpad()
                    }
                    Color.black
                        .frame(height: max(0, kbHeight))
                }
            }
            .animation(.easeOut(duration: 0.18), value: kbHeight)

            VStack {
                minimalFloatingPill(safeInsets: safeInsets)
                Spacer()
            }
        }
    }

    // MARK: - Strict Non-Overlapping Split (Zero Bottom-Screen Occlusion on Duo Fold)

    private func nonOverlappingSplitView(
        containerSize: CGSize,
        divisions: [CGRect],
        layout: AdaptiveLayoutProfile
    ) -> some View {
        let totalH = max(1, containerSize.height)
        let horizontalHinge = divisions.first { $0.width > $0.height && $0.minY > 60 && $0.maxY < totalH - 60 }

        let topHeight: CGFloat
        let hingeGap: CGFloat
        let bottomHeight: CGFloat

        if let hinge = horizontalHinge {
            topHeight = max(120, hinge.minY)
            hingeGap = max(0, hinge.height)
            bottomHeight = max(180, totalH - topHeight - hingeGap)
        } else {
            let ratio = layout.consolePlacement == .nativeFoldSplit ? 0.50 : layout.bottomConsoleHeightRatio
            bottomHeight = max(215, totalH * ratio)
            hingeGap = 0
            topHeight = max(120, totalH - bottomHeight)
        }

        return VStack(spacing: 0) {
            sessionViewportPane
                .frame(maxWidth: .infinity)
                .frame(height: topHeight)
                .clipped()

            if hingeGap > 0 {
                Color.black.frame(height: hingeGap)
            }

            LowerInputDeckView(
                session: session,
                allowCollapse: layout.consolePlacement != .nativeFoldSplit,
                onDisconnect: closeSession
            )
            .frame(maxWidth: .infinity)
            .frame(height: bottomHeight)
        }
        .background(Color.black)
    }

    // MARK: - Viewport Pane (Measures Exact Canvas Size for Adaptive Full-Fill Resolution)

    private var sessionViewportPane: some View {
        GeometryReader { viewportGeo in
            ZStack {
                switch session.activeEngine {
                case .graphical:
                    MetalViewportView(
                        camera: session.camera,
                        pointer: session.pointer,
                        frameBridge: session.frameCoordinator
                    )
                    if session.showVisualOverlay {
                        DebugVisualOverlayCanvas(
                            camera: session.camera,
                            focusEngine: session.focusEngine,
                            posture: session.posture
                        )
                    }

                case .terminal:
                    TerminalViewportView(
                        buffer: session.terminalBuffer,
                        fontSize: $session.terminalFontSize
                    )
                }

                if !session.isConnected {
                    connectionStatusOverlay
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .onAppear {
                session.updateViewportSize(viewportGeo.size, displayScale: displayScale)
            }
            .onChange(of: viewportGeo.size) { _, newSize in
                session.updateViewportSize(newSize, displayScale: displayScale)
            }
        }
    }

    private var connectionStatusOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(.white)
            Text("[\(session.profile.protocolKind.shortTag)] \(session.statusMessage)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button("立即重连") {
                    session.reconnectNow()
                }
                .buttonStyle(.borderedProminent)

                Button("查看日志") {
                    session.showDebugHUD = true
                }
                .buttonStyle(.bordered)
                .tint(.white)

                Button("退出", role: .destructive, action: closeSession)
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .padding(18)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, 24)
    }

    // MARK: - Minimal Top Floating Pill (Keeps Windows Taskbar 100% Unobstructed)

    private func minimalFloatingPill(safeInsets: EdgeInsets) -> some View {
        HStack(spacing: 8) {
            if session.isGraphical {
                pillButton(
                    symbol: session.pointer.mode.systemImage,
                    active: false,
                    label: session.pointer.mode.rawValue
                ) {
                    session.pointer.toggleMode()
                }

                pillButton(
                    symbol: "hand.draw",
                    active: session.pointer.dragLockEnabled,
                    label: "拖拽模式"
                ) {
                    session.pointer.toggleDragLock()
                }
            }

            pillButton(
                symbol: "keyboard",
                active: session.deck.isNativeKeyboardActive,
                label: "原生键盘"
            ) {
                session.deck.toggleMode()
            }

            Menu {
                if session.isGraphical {
                    Button {
                        session.posture.toggleConsoleDrawer()
                    } label: {
                        Label("分屏触控板模式", systemImage: "rectangle.split.1x2")
                    }

                    Toggle("点击输入框自动唤起键盘", isOn: Binding(
                        get: { session.deck.autoSwitchOnTextInput },
                        set: { session.deck.autoSwitchOnTextInput = $0 }
                    ))

                    Button {
                        session.resetViewportOverview()
                    } label: {
                        Label("还原 100% 画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                    }
                }
                Menu("键盘系统映射 (\(session.keyboard.activeOS.displayTitle))") {
                    ForEach(RemoteKeyboardOS.allCases) { os in
                        Button(os.displayTitle) { session.keyboard.setOS(os) }
                    }
                }
                Button {
                    session.showDebugHUD.toggle()
                } label: {
                    Label(session.showDebugHUD ? "隐藏诊断日志" : "查看诊断日志", systemImage: "ladybug")
                }
                Divider()
                Button(role: .destructive, action: closeSession) {
                    Label("断开连接", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 30, height: 28)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial.opacity(0.85), in: Capsule())
        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
        .padding(.top, max(8, safeInsets.top + 2))
    }

    private func pillButton(symbol: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(active ? .white : .white.opacity(0.9))
                .frame(width: 30, height: 28)
                .background(active ? Color.accentColor : Color.clear, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func closeSession() {
        session.disconnect()
        onClose()
    }

    private func extractReservedRegions(from proxy: GeometryProxy) -> (divisions: [CGRect], occlusions: [CGRect]) {
        if #available(iOS 27.1, *) {
            return (
                proxy.reservedRegions(kind: .division).map(\.frame),
                proxy.reservedRegions(kind: .occlusion).map(\.frame)
            )
        }
        return ([], [])
    }
}

private struct OptionalHingeObserverModifier: ViewModifier {
    let posture: DevicePostureCoordinator

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                posture.updateHinge(context.hinge)
            }
        } else {
            content
        }
    }
}
