import SwiftUI
import UIKit

public struct RemoteSessionView: View {
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    public let profile: HostProfile
    public let credentials: ConnectionCredentials
    public let onClose: () -> Void

    @State private var activeEngine: ActiveSessionEngine
    @State private var camera = ViewportCamera()
    @State private var focusEngine = FocusAnchorEngine()
    @State private var frameCoordinator = MetalFrameCoordinator()
    @State private var terminalBuffer = TerminalBuffer()
    @State private var terminalFontSize: CGFloat = 14
    @State private var posture = DevicePostureCoordinator()
    @State private var netWatcher = NetworkPathWatcher()

    @State private var isConnected = false
    @State private var statusMessage = "正在连接..."
    @State private var transportSummary = "连接中"
    @State private var activeEndpointIndex = 0
    @State private var showDebugHUD = false
    @State private var showVisualOverlay = false
    @State private var resizeDebounceTask: Task<Void, Never>?

    public init(profile: HostProfile, credentials: ConnectionCredentials, onClose: @escaping () -> Void) {
        self.profile = profile
        self.credentials = credentials
        self.onClose = onClose
        self._activeEngine = State(initialValue: RemoteEngineFactory.makeEngine(for: profile.protocolKind))
    }

    public var body: some View {
        GeometryReader { outerProxy in
            let regions = extractReservedRegions(from: outerProxy)
            let divisions = regions.divisions
            let occlusions = regions.occlusions
            let layout = posture.layoutProfile

            Group {
                switch layout.consolePlacement {
                case .nativeFoldSplit:
                    if #available(iOS 27.1, *) {
                        // Native iPhone Duo hardware fold split via iOS 27.1 ArrangementView(.overlay):
                        // secondary sits in background/top half; primary sits in foreground/bottom half.
                        ArrangementView {
                            dockedConsolePane(allowCollapse: false)
                        } secondary: {
                            sessionViewportPane
                        }
                        .arrangementViewStyle(.overlay)
                    } else {
                        let consoleHeight = max(210, outerProxy.size.height * layout.bottomConsoleHeightRatio)
                        VStack(spacing: 0) {
                            sessionViewportPane
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            dockedConsolePane(allowCollapse: true)
                                .frame(height: consoleHeight)
                        }
                    }

                case .dockedBottomSplit:
                    // Adaptive top/bottom split for all standard iPhone sizes (SE/mini/Pro/Pro Max) & manual split
                    let consoleHeight = max(210, outerProxy.size.height * layout.bottomConsoleHeightRatio)
                    VStack(spacing: 0) {
                        sessionViewportPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        dockedConsolePane(allowCollapse: true)
                            .frame(height: consoleHeight)
                    }

                case .floatingCompactPill:
                    ZStack(alignment: .bottom) {
                        sessionViewportPane
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        floatingPillOverlay(safeInsets: outerProxy.safeAreaInsets)
                    }
                }
            }
            .onAppear {
                posture.updateGeometry(
                    containerSize: outerProxy.size,
                    safeAreaInsets: outerProxy.safeAreaInsets,
                    horizontalSizeClass: horizontalSizeClass,
                    verticalSizeClass: verticalSizeClass,
                    divisions: divisions,
                    occlusions: occlusions
                )
                // Open docked console automatically on SSH sessions so user can type immediately
                if profile.protocolKind == .ssh && !posture.layoutProfile.isConsoleDocked {
                    posture.consoleDrawerExpanded = true
                }
            }
            .onChange(of: outerProxy.size) { _, newSize in
                posture.updateGeometry(
                    containerSize: newSize,
                    safeAreaInsets: outerProxy.safeAreaInsets,
                    horizontalSizeClass: horizontalSizeClass,
                    verticalSizeClass: verticalSizeClass,
                    divisions: divisions,
                    occlusions: occlusions
                )
                scheduleDisplayResizeIfNeeded(for: newSize)
            }
            .onChange(of: divisions) { _, newDivisions in
                posture.updateGeometry(
                    containerSize: outerProxy.size,
                    safeAreaInsets: outerProxy.safeAreaInsets,
                    horizontalSizeClass: horizontalSizeClass,
                    verticalSizeClass: verticalSizeClass,
                    divisions: newDivisions,
                    occlusions: occlusions
                )
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .statusBarHidden(true)
        .modifier(OptionalHingeObserverModifier(posture: posture))
        .onChange(of: posture.layoutProfile) { _, newProfile in
            // Sync focus zoom recommendation & keyboard occlusion shift for every iPhone resolution
            camera.focusZoomScale = newProfile.recommendedFocusZoom
            let viewH = max(newProfile.containerSize.height, 1)
            camera.bottomOccludedFraction = newProfile.consolePlacement == .floatingCompactPill
                ? min(0.60, newProfile.keyboardHeight / viewH)
                : 0.0
            focusEngine.setLaptopFoldedFocus(newProfile.isConsoleDocked || newProfile.keyboardHeight > 20)
        }
        .overlay(alignment: .top) {
            if showDebugHUD {
                DebugHUDView(
                    protocolKind: profile.protocolKind,
                    camera: camera,
                    focusEngine: focusEngine,
                    posture: posture,
                    fps: frameCoordinator.renderedFPS,
                    transportSummary: transportSummary,
                    showVisualOverlay: $showVisualOverlay
                )
                .padding(.top, 12)
                .padding(.horizontal, 12)
            }
        }
        .task {
            focusEngine.bind(camera: camera)
            camera.desktopSize = CGSize(width: CGFloat(profile.desktopWidth), height: CGFloat(profile.desktopHeight))
            await startSessionLoop()
        }
        .task {
            await monitorNetworkPath()
        }
        .onDisappear {
            resizeDebounceTask?.cancel()
            posture.stopObservers()
            netWatcher.stop()
            activeEngine.base.disconnect()
        }
    }

    // MARK: - Viewport Router (Graphical vs Terminal)

    @ViewBuilder
    private var sessionViewportPane: some View {
        ZStack {
            switch activeEngine {
            case let .graphical(graphEngine):
                MetalViewportView(
                    camera: camera,
                    focusEngine: focusEngine,
                    frameBridge: frameCoordinator,
                    enableNativeMultiTouch: profile.enableMultiTouch
                        && graphEngine.capabilities.contains(.nativeMultiTouch)
                        && !posture.layoutProfile.isConsoleDocked,
                    onTapRemote: { remotePt in
                        sendMouseClick(engine: graphEngine, at: remotePt, rightButton: false)
                    },
                    onTouchEvent: { event in
                        switch event {
                        case let .began(id, pt):
                            graphEngine.sendTouchBegin(id: id, x: Int32(pt.x), y: Int32(pt.y))
                        case let .moved(id, pt):
                            graphEngine.sendTouchUpdate(id: id, x: Int32(pt.x), y: Int32(pt.y))
                        case let .ended(id, pt):
                            graphEngine.sendTouchEnd(id: id, x: Int32(pt.x), y: Int32(pt.y))
                        }
                    }
                )

                if showVisualOverlay {
                    DebugVisualOverlayCanvas(camera: camera, focusEngine: focusEngine, posture: posture)
                }

            case .terminal:
                TerminalViewportView(buffer: terminalBuffer, fontSize: $terminalFontSize)
            }

            if !isConnected {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(.white)
                    Text("[\(profile.protocolKind.shortTag)] \(statusMessage)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    Button("返回主机列表") {
                        activeEngine.base.disconnect()
                        onClose()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(20)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding(.horizontal, 24)
            }
        }
        .background(Color.black)
    }

    private func floatingPillOverlay(safeInsets: EdgeInsets) -> some View {
        HStack(spacing: 14) {
            Button {
                posture.toggleConsoleDrawer()
            } label: {
                Label(
                    profile.protocolKind == .ssh ? "终端键盘" : "键盘/触控板",
                    systemImage: "keyboard"
                )
                .font(.caption.weight(.semibold))
            }

            if profile.protocolKind.category == .graphicalDesktop {
                Button {
                    focusEngine.toggleOverviewZoom()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
            }

            Button {
                showDebugHUD.toggle()
            } label: {
                Image(systemName: "ladybug")
            }

            Button(role: .destructive) {
                activeEngine.base.disconnect()
                onClose()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(radius: 8)
        .padding(.bottom, max(16, safeInsets.bottom + 8))
    }

    private func dockedConsolePane(allowCollapse: Bool) -> some View {
        AdaptiveConsoleView(
            protocolKind: profile.protocolKind,
            layoutProfile: posture.layoutProfile,
            onSendKey: { key, isDown in
                switch activeEngine {
                case let .graphical(graphEngine):
                    if isDown { focusEngine.recordKeystroke(isFocusJump: key.isFocusJumpKey) }
                    graphEngine.sendKey(key, isDown: isDown)
                case let .terminal(termEngine):
                    if isDown { termEngine.sendKey(key, modifiers: []) }
                }
            },
            onSendText: { text in
                switch activeEngine {
                case let .graphical(graphEngine):
                    focusEngine.recordKeystroke(isFocusJump: false)
                    graphEngine.sendText(text)
                case let .terminal(termEngine):
                    termEngine.sendText(text)
                }
            },
            onSendShortcut: { preset in
                switch activeEngine {
                case let .graphical(graphEngine):
                    let isJump = preset.asciiChar.lowercased() == "l" || preset.asciiChar.lowercased() == "f" || preset.asciiChar == " "
                    focusEngine.recordKeystroke(isFocusJump: isJump)
                    graphEngine.sendCombo(modifier: preset.modifier, asciiChar: preset.asciiChar)
                case let .terminal(termEngine):
                    if let byte = preset.terminalByte {
                        termEngine.sendRawData(Data([byte]))
                    }
                }
            },
            onTrackpadMove: { delta in
                guard case let .graphical(graphEngine) = activeEngine else { return }
                let cur = focusEngine.lastRemotePointer
                let next = CGPoint(
                    x: max(0, min(camera.desktopSize.width - 1, cur.x + delta.x)),
                    y: max(0, min(camera.desktopSize.height - 1, cur.y + delta.y))
                )
                focusEngine.recordPointerMove(next)
                graphEngine.sendMouse(flags: RemotePointerFlags.move.rawValue, x: UInt16(next.x), y: UInt16(next.y))
            },
            onTrackpadClick: { isRight in
                guard case let .graphical(graphEngine) = activeEngine else { return }
                let pt = focusEngine.lastRemotePointer
                focusEngine.recordTapAnchor(pt)
                sendMouseClick(engine: graphEngine, at: pt, rightButton: isRight)
            },
            onTrackpadScroll: { delta in
                guard case let .graphical(graphEngine) = activeEngine else { return }
                let pt = focusEngine.lastRemotePointer
                let x = UInt16(max(0, min(camera.desktopSize.width - 1, pt.x)))
                let y = UInt16(max(0, min(camera.desktopSize.height - 1, pt.y)))
                if abs(delta.y) >= 2 {
                    graphEngine.sendScroll(delta: Int16(clamping: Int(delta.y * 3)), horizontal: false, x: x, y: y)
                }
                if abs(delta.x) >= 2 {
                    graphEngine.sendScroll(delta: Int16(clamping: Int(delta.x * 3)), horizontal: true, x: x, y: y)
                }
            },
            onFocusCursor: { focusEngine.focusOnCurrentCursor() },
            onToggleZoom: { focusEngine.toggleOverviewZoom() },
            onCollapseConsole: allowCollapse ? { @MainActor in
                posture.consoleDrawerExpanded = false
                posture.setManualLaptopOverride(false)
            } : nil,
            onToggleDebugHUD: { showDebugHUD.toggle() },
            onDisconnect: {
                activeEngine.base.disconnect()
                onClose()
            }
        )
    }

    private func sendMouseClick(engine: any GraphicalDesktopEngine, at point: CGPoint, rightButton: Bool) {
        let x = UInt16(max(0, min(camera.desktopSize.width - 1, point.x)))
        let y = UInt16(max(0, min(camera.desktopSize.height - 1, point.y)))
        let btn: RemotePointerFlags = rightButton ? .button2 : .button1
        engine.sendMouse(flags: (btn.union(.down)).rawValue, x: x, y: y)
        engine.sendMouse(flags: btn.rawValue, x: x, y: y)
    }

    private func connectCandidate(at index: Int) {
        let endpoints = profile.candidateEndpoints
        guard index < endpoints.count else {
            statusMessage = "所有地址均无法连接，请检查网络或端口转发"
            return
        }
        let target = endpoints[index]
        statusMessage = "正在连接 \(target.displayAddress)..."
        DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "尝试连接[\(index)]: \(target.displayAddress)")
        activeEngine.base.connect(profile: profile, endpoint: target, credentials: credentials)
    }

    private func startSessionLoop() async {
        activeEndpointIndex = 0
        connectCandidate(at: 0)

        switch activeEngine {
        case let .graphical(graphEngine):
            for await event in graphEngine.events {
                switch event {
                case let .connected(width, height, transport):
                    isConnected = true
                    transportSummary = transport
                    camera.desktopSize = CGSize(width: width, height: height)
                    DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "已连接 \(width)x\(height) (\(transport))")

                case let .disconnected(error):
                    handleDisconnect(error)

                case let .frame(packet):
                    if Int(camera.desktopSize.width) != packet.width || Int(camera.desktopSize.height) != packet.height {
                        camera.desktopSize = CGSize(width: packet.width, height: packet.height)
                    }
                    let needDiff = focusEngine.needsMetalFrameDiff
                    let metalDiff = frameCoordinator.uploadFrame(packet, computeDiff: needDiff)
                    focusEngine.processFrameUpdate(
                        dirtyRect: packet.dirtyRect,
                        metalDiffRect: metalDiff,
                        timestamp: packet.timestamp
                    )

                case let .pointerShape(packet):
                    frameCoordinator.uploadPointer(packet)
                    focusEngine.recordPointerShape(packet)

                case let .pointerMoved(x, y):
                    focusEngine.recordPointerMove(CGPoint(x: x, y: y))

                case let .clipboardReceived(text):
                    if profile.enableClipboard {
                        UIPasteboard.general.string = text
                    }

                case let .log(level, message):
                    DiagnosticLog.shared.log(level, category: profile.protocolKind.shortTag, message)
                }
            }

        case let .terminal(termEngine):
            for await event in termEngine.events {
                switch event {
                case let .connected(banner):
                    isConnected = true
                    transportSummary = "SSH · \(banner)"
                    DiagnosticLog.shared.log(.info, category: "SSH", "已连接: \(banner)")

                case let .disconnected(error):
                    handleDisconnect(error)

                case let .output(data):
                    terminalBuffer.append(data: data)

                case let .titleChanged(title):
                    transportSummary = "SSH · \(title)"

                case let .log(level, message):
                    DiagnosticLog.shared.log(level, category: "SSH", message)
                }
            }
        }
    }

    private func handleDisconnect(_ error: String?) {
        isConnected = false
        if let error {
            statusMessage = error
            DiagnosticLog.shared.log(.error, category: profile.protocolKind.shortTag, error)
            let nextIndex = activeEndpointIndex + 1
            if nextIndex < profile.candidateEndpoints.count {
                activeEndpointIndex = nextIndex
                connectCandidate(at: nextIndex)
            }
        } else {
            statusMessage = "已断开连接"
        }
    }

    private func monitorNetworkPath() async {
        var lastStatus: NetworkPathStatus?
        for await status in netWatcher.statusStream() {
            defer { lastStatus = status }
            guard let prev = lastStatus, prev != status else { continue }
            DiagnosticLog.shared.log(.info, category: "Net", "网络切换: \(prev.summary) -> \(status.summary)")
            if status.isSatisfied && !isConnected {
                activeEndpointIndex = 0
                connectCandidate(at: 0)
            }
        }
    }

    private func scheduleDisplayResizeIfNeeded(for size: CGSize) {
        guard isConnected,
              !posture.layoutProfile.isConsoleDocked,
              case let .graphical(graphEngine) = activeEngine,
              graphEngine.capabilities.contains(.dynamicResize) else { return }
        resizeDebounceTask?.cancel()
        resizeDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            let preferred = posture.layoutProfile.preferredRemoteResolution
            let scale = max(displayScale, 1.0)
            let targetW = UInt32(max(800, min(3840, Int(max(preferred.width, size.width * scale)))))
            let targetH = UInt32(max(600, min(2400, Int(max(preferred.height, size.height * scale)))))
            graphEngine.requestResize(width: targetW, height: targetH, scaleFactor: 150)
        }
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
