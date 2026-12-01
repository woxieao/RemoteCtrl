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
    @State private var showInputGuide: Bool = false
    @State private var isClosing: Bool = false
    @AppStorage("decktop.floatingPill.normX") private var pillNormX: Double = 0.5
    @AppStorage("decktop.floatingPill.normY") private var pillNormY: Double = 0.0
    @GestureState private var pillDragOffset: CGSize = .zero
    public let onClose: () -> Void

    public init(profile: HostProfile, credentials: ConnectionCredentials, onClose: @escaping () -> Void) {
        self._session = State(initialValue: RemoteSessionController(profile: profile, credentials: credentials))
        self.onClose = onClose
    }

    public var body: some View {
        let bridges = session.bridges

        ZStack {
            GeometryReader { outerProxy in
                let divisions = extractDivisionRegions(from: outerProxy)
                let layout = session.layoutProfile
                let split = session.splitMetrics(for: outerProxy.size, divisions: divisions)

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
                        draggableFloatingPill(
                            containerSize: outerProxy.size,
                            safeInsets: outerProxy.safeAreaInsets
                        )
                    }
                }
                .onAppear {
                    session.updateGeometry(
                        containerSize: outerProxy.size,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: divisions
                    )
                }
                .onChange(of: outerProxy.size) { _, newSize in
                    session.updateGeometry(
                        containerSize: newSize,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: divisions
                    )
                }
                .onChange(of: divisions) { _, newDivisions in
                    session.updateGeometry(
                        containerSize: outerProxy.size,
                        safeAreaInsets: outerProxy.safeAreaInsets,
                        horizontalSizeClass: horizontalSizeClass,
                        verticalSizeClass: verticalSizeClass,
                        divisions: newDivisions
                    )
                }
            }
        }
        .ignoresSafeArea(.all)
        .ignoresSafeArea(.keyboard)
        .statusBarHidden(true)
        .defersSystemGestures(on: .all)
        .modifier(OptionalHingeObserverModifier(session: session))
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
                    desktopSize: session.desktopSize,
                    layoutProfile: session.layoutProfile,
                    hingeAngleDegrees: session.hingeAngleDegrees,
                    isConsoleDrawerExpanded: session.isConsoleDrawerExpanded,
                    fps: session.renderedFPS,
                    transportSummary: session.transportSummary
                ) { expanded in
                    session.setConsoleDrawerExpanded(expanded)
                }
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
        .sheet(isPresented: $showInputGuide) {
            InputGuideSheet()
        }
    }

    // MARK: - Viewport Pane (Measures Exact Canvas Size for Adaptive Full-Fill Resolution)

    private var sessionViewportPane: some View {
        let bridges = session.bridges
        return GeometryReader { viewportGeo in
            ZStack {
                if session.isGraphical {
                    MetalViewportView(
                        camera: bridges.camera,
                        pointer: bridges.pointer,
                        frameBridge: bridges.frameCoordinator
                    ) { remotePoint in
                        session.handleViewportTap(at: remotePoint)
                    }
                } else {
                    SSHTerminalViewportView(
                        coordinator: bridges.terminalCoordinator,
                        onResize: { cols, rows in
                            session.resizeTerminal(columns: cols, rows: rows)
                        },
                        onSendRaw: { data in
                            session.sendRawTerminalData(data)
                        },
                        onTitleChanged: { title in
                            session.updateTerminalTitle(title)
                        },
                        onClipboardCopy: { text in
                            session.receiveRemoteClipboardText(text)
                        }
                    )
                }

                if session.isGraphical && session.viewportZoomScale > 1.05 {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Button {
                                session.resetViewport()
                            } label: {
                                HStack(spacing: 4) {
                                    Text(String(format: "%.1f×", session.viewportZoomScale))
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.system(size: 10.5, weight: .bold))
                                }
                                .foregroundStyle(.white.opacity(0.94))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7))
                                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 12)
                            .padding(.bottom, 12)
                        }
                    }
                    .transition(.opacity)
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
        let isInitialConnecting = !session.isReconnecting && session.reconnectAttempt == 0 && session.isConnecting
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

                VStack(spacing: 10) {
                    if !isInitialConnecting {
                        Button {
                            session.reconnectNow()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(L10n.t(zh: "立即重连", en: "Reconnect Now", ja: "今すぐ再接続", ko: "지금 재연결"))
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(Color.white.opacity(0.94), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Button {
                            session.showDebugHUD.toggle()
                        } label: {
                            Text(session.showDebugHUD
                                 ? L10n.t(zh: "隐藏日志", en: "Hide Logs", ja: "ログを隠す", ko: "로그 숨기기")
                                 : L10n.t(zh: "查看日志", en: "View Logs", ja: "ログを見る", ko: "로그 보기"))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white.opacity(0.68))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Circle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 3, height: 3)

                        Button(role: .destructive, action: closeSession) {
                            Text(L10n.t(zh: "退出会话", en: "Close Session", ja: "セッション終了", ko: "세션 종료"))
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Color.red.opacity(0.88))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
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

    // MARK: - Draggable Edge-Snapping Full-Screen Floating Pill

    private func draggableFloatingPill(containerSize: CGSize, safeInsets: EdgeInsets) -> some View {
        let approxPillW: CGFloat = session.isGraphical ? 176 : 106
        let approxPillH: CGFloat = 36
        let minX = max(12, safeInsets.leading + 8) + approxPillW * 0.5
        let maxX = max(minX, containerSize.width - max(12, safeInsets.trailing + 8) - approxPillW * 0.5)
        let minY = max(10, safeInsets.top + 6) + approxPillH * 0.5
        let maxY = max(minY, containerSize.height - max(18, safeInsets.bottom + 10) - approxPillH * 0.5)

        let baseX = minX + CGFloat(min(max(pillNormX, 0), 1)) * (maxX - minX)
        let baseY = minY + CGFloat(min(max(pillNormY, 0), 1)) * (maxY - minY)

        let liveX = min(max(baseX + pillDragOffset.width, minX), maxX)
        let liveY = min(max(baseY + pillDragOffset.height, minY), maxY)

        return HStack(spacing: 8) {
            VStack(spacing: 2.5) {
                Circle().fill(Color.white.opacity(0.42)).frame(width: 2.5, height: 2.5)
                Circle().fill(Color.white.opacity(0.42)).frame(width: 2.5, height: 2.5)
                Circle().fill(Color.white.opacity(0.42)).frame(width: 2.5, height: 2.5)
            }
            .padding(.leading, 2)

            if session.isGraphical {
                pillButton(
                    symbol: session.pointerMode.systemImage,
                    active: false,
                    label: session.pointerMode.displayTitle
                ) {
                    session.togglePointerMode()
                }

                pillButton(
                    symbol: "hand.draw",
                    active: session.isDragLockEnabled,
                    label: L10n.t(zh: "拖拽模式", en: "Drag Lock")
                ) {
                    session.toggleDragLock()
                }
            }

            pillButton(
                symbol: "keyboard",
                active: false,
                label: L10n.t(zh: "展开键鼠面板", en: "Expand Input Deck")
            ) {
                session.expandDeck()
            }

            SessionMoreMenu(
                session: session,
                includesDeckAppearance: true,
                showInputGuide: $showInputGuide,
                onDisconnect: closeSession
            ) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 30, height: 28)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
        .shadow(color: .black.opacity(0.32), radius: 8, y: 2)
        .position(x: liveX, y: liveY)
        .gesture(
            DragGesture(minimumDistance: 8)
                .updating($pillDragOffset) { value, state, _ in
                    state = value.translation
                }
                .onEnded { value in
                    let finalX = min(max(baseX + value.translation.width, minX), maxX)
                    let finalY = min(max(baseY + value.translation.height, minY), maxY)
                    let spanX = max(1, maxX - minX)
                    let spanY = max(1, maxY - minY)

                    // Snap to nearest screen edge (top / bottom / left / right) while preserving along-edge offset
                    let dTop = abs(finalY - minY)
                    let dBottom = abs(maxY - finalY)
                    let dLeft = abs(finalX - minX)
                    let dRight = abs(maxX - finalX)
                    let minDist = min(min(dTop, dBottom), min(dLeft, dRight))

                    var snappedX = finalX
                    var snappedY = finalY
                    if minDist == dTop {
                        snappedY = minY
                    } else if minDist == dBottom {
                        snappedY = maxY
                    } else if minDist == dLeft {
                        snappedX = minX
                    } else {
                        snappedX = maxX
                    }

                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        pillNormX = Double((snappedX - minX) / spanX)
                        pillNormY = Double((snappedY - minY) / spanY)
                    }
                    HapticFeedback.modeSwitch()
                }
        )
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
        guard !isClosing else { return }
        isClosing = true
        session.disconnect()
        onClose()
    }

    private func extractDivisionRegions(from proxy: GeometryProxy) -> [CGRect] {
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .division).map(\.frame)
        }
        return []
    }
}

private struct OptionalHingeObserverModifier: ViewModifier {
    let session: RemoteSessionController

    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in
                session.updateHinge(context.hinge)
            }
        } else {
            content
        }
    }
}
