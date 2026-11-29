import SwiftUI

/// Pure declarative layout container for an active remote session.
/// Uses strict non-overlapping top/bottom split on Duo folded posture so the upper desktop is 100% unobstructed.
public struct RemoteSessionView: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var session: RemoteSessionController
    public let onClose: () -> Void

    public init(profile: HostProfile, credentials: ConnectionCredentials, onClose: @escaping () -> Void) {
        self._session = State(initialValue: RemoteSessionController(profile: profile, credentials: credentials))
        self.onClose = onClose
    }

    public var body: some View {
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
                    ZStack(alignment: .bottom) {
                        sessionViewportPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        minimalFloatingPill(safeInsets: outerProxy.safeAreaInsets)
                    }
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
                if !session.isGraphical && !session.posture.layoutProfile.isConsoleDocked {
                    session.posture.consoleDrawerExpanded = true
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
                session.scheduleDisplayResizeIfNeeded(for: newSize, displayScale: displayScale)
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
        .ignoresSafeArea(.container, edges: .bottom)
        .statusBarHidden(true)
        .modifier(OptionalHingeObserverModifier(posture: session.posture))
        .onChange(of: session.posture.layoutProfile) { _, newProfile in
            // Always keep full 100% overview when posture changes; never auto-zoom unexpectedly.
            session.focusEngine.setLaptopFoldedFocus(newProfile.isConsoleDocked)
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
                .padding(.top, 12)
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

    // MARK: - Viewport Pane

    private var sessionViewportPane: some View {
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
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(.white)
                    Text("[\(session.profile.protocolKind.shortTag)] \(session.statusMessage)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("返回主机列表", action: closeSession)
                        .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24)
            }
        }
        .background(Color.black)
    }

    // MARK: - Minimal Full-Screen Floating Pill (Single Screen / Flat Tablet)

    private func minimalFloatingPill(safeInsets: EdgeInsets) -> some View {
        HStack(spacing: 10) {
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

            pillButton(symbol: "keyboard", active: false, label: "键盘与触控板") {
                session.posture.toggleConsoleDrawer()
            }

            Menu {
                if session.isGraphical {
                    Button {
                        session.resetViewportOverview()
                    } label: {
                        Label("还原 100% 画面", systemImage: "arrow.up.left.and.down.right.magnifyingglass")
                    }
                }
                Menu("键盘布局 (\(session.keyboard.activeOS.displayTitle))") {
                    ForEach(RemoteKeyboardOS.allCases) { os in
                        Button(os.displayTitle) { session.keyboard.setOS(os) }
                    }
                }
                Button {
                    session.showDebugHUD.toggle()
                } label: {
                    Label(session.showDebugHUD ? "隐藏诊断" : "显示诊断", systemImage: "ladybug")
                }
                Divider()
                Button(role: .destructive, action: closeSession) {
                    Label("断开连接", systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 32)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .padding(.bottom, max(14, safeInsets.bottom + 6))
    }

    private func pillButton(symbol: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? .white : .primary)
                .frame(width: 34, height: 32)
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
