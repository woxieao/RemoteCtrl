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
        let isInitialConnecting = !session.isReconnecting && session.reconnectAttempt == 0 && session.statusMessage.contains("正在连接")
        let isFailed = !session.isReconnecting && !isInitialConnecting
        let badgeColor: Color = isFailed ? .red : (session.isReconnecting ? .orange : .cyan)
        let statusLines = session.statusMessage
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
            .map(String.init)
        let primaryLine = statusLines.first ?? session.statusMessage
        let detailLine = statusLines.count > 1 ? statusLines[1] : nil

        return ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                // Semantic status badge
                ZStack {
                    Circle()
                        .fill(badgeColor.opacity(0.14))
                        .frame(width: 48, height: 48)
                    Circle()
                        .strokeBorder(badgeColor.opacity(0.32), lineWidth: 1)
                        .frame(width: 48, height: 48)

                    if isFailed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(badgeColor)
                    } else {
                        ProgressView()
                            .tint(badgeColor)
                            .scaleEffect(1.05)
                    }
                }

                // Host header + protocol capsule
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Text(session.profile.name)
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(session.profile.protocolKind.shortTag)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white.opacity(0.82))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.12), in: Capsule())
                    }

                    Text(primaryLine)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.86))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    if let detailLine {
                        Text(detailLine)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.54))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }
                }

                // Restrained primary action + quiet secondary links
                VStack(spacing: 10) {
                    if !isInitialConnecting {
                        Button {
                            session.reconnectNow()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("立即重连")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(Color.white.opacity(0.94), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 20) {
                        Button {
                            session.showDebugHUD.toggle()
                        } label: {
                            Text(session.showDebugHUD ? "隐藏日志" : "查看日志")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white.opacity(0.68))
                        }
                        .buttonStyle(.plain)

                        Circle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 3, height: 3)

                        Button(role: .destructive, action: closeSession) {
                            Text("退出会话")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.red.opacity(0.88))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 22)
            .frame(maxWidth: 310)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(red: 0.07, green: 0.08, blue: 0.10).opacity(0.55))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
            .padding(.horizontal, 24)
        }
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
                symbol: "keyboard",
                active: false,
                label: "展开键鼠面板"
            ) {
                session.deck.showUnifiedDeck(lockTrackpad: false)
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
