import SwiftUI

/// Pure declarative layout container for an active remote session.
/// - Keeps a single persistent `MetalViewportView` across fold/unfold transitions so the `MTKView`
///   is never torn down or flashed blank when docking/undocking the lower input deck.
/// - Edge-to-edge full-screen rendering with `.ignoresSafeArea(.all)` + `.ignoresSafeArea(.keyboard)`
///   and game-grade `.defersSystemGestures(on: .all)`.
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
            // Single UIKit bridge summoning iOS / Sogou keyboard with genuine inputAccessoryView glued to its top edge
            NativeKeyboardHost(
                isActive: session.deck.isSystemKeyboardActive,
                keyboard: session.keyboard,
                onDismissedBySystem: {
                    session.deck.handleSystemKeyboardDismissed()
                }
            )
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)

            GeometryReader { outerProxy in
                let regions = extractReservedRegions(from: outerProxy)
                let layout = session.posture.layoutProfile
                let split = computeSplitMetrics(
                    containerSize: outerProxy.size,
                    divisions: regions.divisions,
                    layout: layout
                )

                ZStack(alignment: .top) {
                    // Single persistent VStack keeps `sessionViewportPane` (and its MTKView) alive across all postures
                    VStack(spacing: 0) {
                        sessionViewportPane
                            .frame(maxWidth: .infinity)
                            .frame(height: split.isDocked ? split.topHeight : nil)
                            .frame(maxHeight: split.isDocked ? split.topHeight : .infinity)
                            .clipped()

                        if split.isDocked {
                            if split.hingeGap > 0 {
                                Color.black.frame(height: split.hingeGap)
                            }

                            LowerInputDeckView(
                                session: session,
                                allowCollapse: layout.consolePlacement != .nativeFoldSplit,
                                onDisconnect: closeSession
                            )
                            .frame(maxWidth: .infinity)
                            .frame(height: split.bottomHeight)
                            .clipped()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)

                    if !split.isDocked {
                        minimalFloatingPill(safeInsets: outerProxy.safeAreaInsets)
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
            switch phase {
            case .active:
                session.handleScenePhaseActive()
            case .background:
                session.handleScenePhaseBackground()
            default:
                break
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

    // MARK: - Split Metrics (Uses Cached Hinge Gap to Prevent Double Resize on Subsequent Folds)

    private struct SplitMetrics {
        let isDocked: Bool
        let topHeight: CGFloat
        let hingeGap: CGFloat
        let bottomHeight: CGFloat
    }

    private func computeSplitMetrics(
        containerSize: CGSize,
        divisions: [CGRect],
        layout: AdaptiveLayoutProfile
    ) -> SplitMetrics {
        guard layout.isConsoleDocked else {
            return SplitMetrics(isDocked: false, topHeight: containerSize.height, hingeGap: 0, bottomHeight: 0)
        }

        let totalH = max(1, containerSize.height)
        let horizontalHinge = divisions.first { $0.width > $0.height && $0.minY > 60 && $0.maxY < totalH - 60 }

        if let hinge = horizontalHinge {
            let topH = max(120, hinge.minY)
            let gap = max(0, hinge.height)
            let bottomH = max(180, totalH - topH - gap)
            return SplitMetrics(isDocked: true, topHeight: topH, hingeGap: gap, bottomHeight: bottomH)
        }

        if layout.consolePlacement == .nativeFoldSplit {
            let gap = session.posture.cachedHorizontalHingeGap
            let half = max(120, (totalH - gap) * 0.5)
            return SplitMetrics(isDocked: true, topHeight: half, hingeGap: gap, bottomHeight: max(180, totalH - half - gap))
        }

        let bottomH = max(240, totalH * layout.bottomConsoleHeightRatio)
        let topH = max(120, totalH - bottomH)
        return SplitMetrics(isDocked: true, topHeight: topH, hingeGap: 0, bottomHeight: bottomH)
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

    // MARK: - Minimal Top Floating Pill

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
                symbol: "laptopcomputer",
                active: false,
                label: "笔记本键盘"
            ) {
                session.deck.showUnifiedDeck()
                session.posture.toggleConsoleDrawer()
            }

            pillButton(
                symbol: "globe",
                active: session.deck.isSystemKeyboardActive,
                label: "系统输入法"
            ) {
                session.deck.toggleSystemKeyboard()
            }

            Menu {
                if session.isGraphical {
                    Button {
                        session.resetViewportOverview()
                    } label: {
                        Label("还原 100% 画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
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
