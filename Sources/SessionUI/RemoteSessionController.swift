import CoreGraphics
import Foundation
import Observation
import UIKit

/// Single coordination root for an active remote session.
/// Owns connection lifecycle, automatic reconnection, Desired-vs-Actual display resolution convergence,
/// Dynamic Island Live Activity, network monitoring, event routing, and input controllers.
@MainActor
@Observable
public final class RemoteSessionController {
    public let profile: HostProfile
    public let credentials: ConnectionCredentials

    public let activeEngine: ActiveSessionEngine
    public let camera = ViewportCamera()
    public let focusEngine = FocusAnchorEngine()
    public let frameCoordinator = MetalFrameCoordinator()
    public let terminalBuffer = TerminalBuffer()
    public let posture = DevicePostureCoordinator()
    public let pointer = PointerController()
    public let keyboard: KeyboardController
    public let deck: InputDeckController

    public var terminalFontSize: CGFloat = 14
    public var showDebugHUD: Bool = false
    public var showVisualOverlay: Bool = false

    public private(set) var isConnected: Bool = false
    public private(set) var isReconnecting: Bool = false
    public private(set) var reconnectAttempt: Int = 0
    public private(set) var statusMessage: String = "正在连接..."
    public private(set) var transportSummary: String = "连接中"

    private let displayReconciler = DisplayViewportReconciler()
    private let netWatcher = NetworkPathWatcher()
    private let liveActivity = SessionLiveActivityManager()
    private var activeEndpointIndex: Int = 0
    private var userInitiatedDisconnect: Bool = false
    private var hasEverConnected: Bool = false
    private var hasStartedInitialConnect: Bool = false
    private var reconnectTask: Task<Void, Never>?

    private let maxAutoReconnectAttempts = 6
    private let reconnectDelays: [Int] = [1, 2, 4, 8, 12, 15]

    public init(profile: HostProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
        self.activeEngine = RemoteEngineFactory.makeEngine(for: profile.protocolKind)
        self.keyboard = KeyboardController(os: profile.effectiveKeyboardOS)
        self.deck = InputDeckController(initialMode: .unifiedDeck)

        wireSubcontrollers()
    }

    public var isGraphical: Bool {
        profile.protocolKind.category == .graphicalDesktop
    }

    private func wireSubcontrollers() {
        focusEngine.bind(camera: camera)
        camera.desktopSize = CGSize(width: CGFloat(profile.desktopWidth), height: CGFloat(profile.desktopHeight))
        pointer.desktopSize = camera.desktopSize

        if case let .graphical(graphEngine) = activeEngine {
            pointer.attach(engine: graphEngine)
            displayReconciler.onDispatchResize = { target in
                graphEngine.requestResize(
                    width: target.width,
                    height: target.height,
                    scaleFactor: target.scaleFactor
                )
            }
        }
        keyboard.attach(engine: activeEngine)

        pointer.onPositionUpdated = { [weak self] point in
            self?.focusEngine.recordPointerMove(point)
        }

        HapticFeedback.prepareAll()
    }

    // MARK: - Single-Source Viewport Sizing (Desired-vs-Actual Reconciler)

    public func updateViewportSize(_ size: CGSize, displayScale: CGFloat) {
        displayReconciler.updateViewport(size: size, displayScale: displayScale)
    }

    // MARK: - Lifecycle, Live Activity & Auto-Reconnect

    public func startSessionLoop() async {
        UIApplication.shared.isIdleTimerDisabled = true
        userInitiatedDisconnect = false

        liveActivity.start(
            hostName: profile.name,
            address: profile.primaryEndpoint?.displayAddress ?? profile.address,
            protocolTag: profile.protocolKind.shortTag,
            isConnected: false,
            statusText: "正在连接...",
            transportLabel: profile.protocolKind.shortTag
        )

        if !hasStartedInitialConnect {
            // Brief settle window so hinge/rotation geometry arrives before picking the initial connection resolution
            try? await Task.sleep(for: .milliseconds(120))
            if !hasStartedInitialConnect {
                hasStartedInitialConnect = true
                connectCandidate(at: 0)
            }
        }

        switch activeEngine {
        case let .graphical(graphEngine):
            for await event in graphEngine.events {
                handleGraphicalEvent(event)
            }
        case let .terminal(termEngine):
            for await event in termEngine.events {
                handleTerminalEvent(event)
            }
        }
    }

    public func monitorNetworkPath() async {
        var lastStatus: NetworkPathStatus?
        for await status in netWatcher.statusStream() {
            defer { lastStatus = status }
            guard let prev = lastStatus, prev != status else { continue }
            DiagnosticLog.shared.log(.info, category: "Net", "网络切换: \(prev.summary) -> \(status.summary)")
            if status.isSatisfied && !isConnected && !userInitiatedDisconnect {
                reconnectNow()
            }
        }
    }

    public func handleScenePhaseBackground() {
        guard !userInitiatedDisconnect else { return }
        keyboard.releaseAllKeys()
        pointer.releaseAllButtons()
        liveActivity.beginBackgroundGracePeriod()
    }

    public func handleScenePhaseActive() {
        liveActivity.endBackgroundGracePeriod()
        guard !userInitiatedDisconnect, !isConnected, hasStartedInitialConnect else { return }
        DiagnosticLog.shared.log(.info, category: "Session", "回到前台检测到断线 -> 立即自动重连")
        reconnectNow()
    }

    public func reconnectNow() {
        guard !userInitiatedDisconnect else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        isReconnecting = true
        activeEndpointIndex = 0
        connectCandidate(at: 0)
    }

    public func disconnect() {
        userInitiatedDisconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        displayReconciler.markDisconnected()
        pointer.releaseAllButtons()
        keyboard.releaseAllKeys()
        posture.stopObservers()
        netWatcher.stop()
        liveActivity.end()
        activeEngine.base.disconnect()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    public func resetViewportOverview() {
        camera.resetOverview()
        HapticFeedback.modeSwitch()
    }

    private func connectCandidate(at index: Int) {
        let endpoints = profile.candidateEndpoints
        guard index < endpoints.count else {
            scheduleAutoReconnect(lastError: "无法连接到主机，请检查网络")
            return
        }
        let target = endpoints[index]
        let matched = displayReconciler.initialConnectionTarget(
            fallbackWidth: profile.desktopWidth,
            fallbackHeight: profile.desktopHeight
        )

        var effectiveProfile = profile
        effectiveProfile.desktopWidth = matched.width
        effectiveProfile.desktopHeight = matched.height

        statusMessage = reconnectAttempt > 0
            ? "正在重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts)) \(target.displayAddress)..."
            : "正在连接 \(target.displayAddress)..."
        DiagnosticLog.shared.log(
            .info,
            category: profile.protocolKind.shortTag,
            "尝试连接[\(index)]: \(target.displayAddress) (\(matched.width)x\(matched.height) @\(matched.scaleFactor)%)"
        )
        liveActivity.update(
            isConnected: false,
            statusText: reconnectAttempt > 0 ? "重连中 (\(reconnectAttempt)/\(maxAutoReconnectAttempts))" : "正在连接...",
            transportLabel: profile.protocolKind.shortTag
        )
        activeEngine.base.connect(profile: effectiveProfile, endpoint: target, credentials: credentials)
    }

    private func handleGraphicalEvent(_ event: GraphicalSessionEvent) {
        switch event {
        case let .connected(width, height, transport):
            isConnected = true
            isReconnecting = false
            hasEverConnected = true
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            transportSummary = transport
            updateDesktopSize(width: width, height: height)
            camera.resetOverview()
            DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "已连接 \(width)x\(height) (\(transport))")
            liveActivity.update(isConnected: true, statusText: "已连接", transportLabel: transport)

            let supportsResize = activeEngine.base.capabilities.contains(.dynamicResize)
            displayReconciler.markConnected(
                actualWidth: width,
                actualHeight: height,
                supportsDynamicResize: supportsResize
            )

        case .dynamicDisplayReady:
            displayReconciler.markDynamicDisplayReady()

        case let .disconnected(error):
            handleDisconnect(error)

        case let .frame(packet):
            if Int(camera.desktopSize.width) != packet.width || Int(camera.desktopSize.height) != packet.height {
                updateDesktopSize(width: packet.width, height: packet.height)
            }
            let metalDiff = frameCoordinator.uploadFrame(packet, computeDiff: focusEngine.needsMetalFrameDiff)
            focusEngine.processFrameUpdate(
                dirtyRect: packet.dirtyRect,
                metalDiffRect: metalDiff,
                timestamp: packet.timestamp
            )

        case let .pointerShape(packet):
            frameCoordinator.uploadPointer(packet)
            focusEngine.recordPointerShape(packet)

        case let .pointerMoved(x, y):
            pointer.syncRemotePositionFromServer(CGPoint(x: x, y: y))

        case let .clipboardReceived(text):
            if profile.enableClipboard {
                UIPasteboard.general.string = text
            }

        case let .log(level, message):
            DiagnosticLog.shared.log(level, category: profile.protocolKind.shortTag, message)
        }
    }

    private func handleTerminalEvent(_ event: TerminalSessionEvent) {
        switch event {
        case let .connected(banner):
            isConnected = true
            isReconnecting = false
            hasEverConnected = true
            reconnectAttempt = 0
            reconnectTask?.cancel()
            transportSummary = "SSH · \(banner)"
            DiagnosticLog.shared.log(.info, category: "SSH", "已连接: \(banner)")
            liveActivity.update(isConnected: true, statusText: "已连接", transportLabel: "SSH")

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

    private func handleDisconnect(_ error: String?) {
        let wasConnected = isConnected
        isConnected = false
        displayReconciler.markDisconnected()
        pointer.releaseAllButtons()
        keyboard.releaseAllKeys()

        guard !userInitiatedDisconnect else {
            statusMessage = "已断开连接"
            return
        }

        let reason = error ?? "远程连接中断"
        DiagnosticLog.shared.log(.error, category: profile.protocolKind.shortTag, "连接断开(wasConnected=\(wasConnected)): \(reason)")
        liveActivity.update(isConnected: false, statusText: "已断开，准备重连", transportLabel: transportSummary)

        let nextIndex = activeEndpointIndex + 1
        if nextIndex < profile.candidateEndpoints.count {
            activeEndpointIndex = nextIndex
            connectCandidate(at: nextIndex)
            return
        }

        if isAuthenticationFailure(reason) {
            isReconnecting = false
            statusMessage = reason
            liveActivity.update(isConnected: false, statusText: "验证失败", transportLabel: transportSummary)
            return
        }

        if hasEverConnected || wasConnected || reconnectAttempt < maxAutoReconnectAttempts {
            scheduleAutoReconnect(lastError: reason)
        } else {
            isReconnecting = false
            statusMessage = reason
        }
    }

    private func scheduleAutoReconnect(lastError: String) {
        guard !userInitiatedDisconnect else { return }
        guard reconnectAttempt < maxAutoReconnectAttempts else {
            isReconnecting = false
            statusMessage = "已尝试重连 \(maxAutoReconnectAttempts) 次失败：\n\(lastError)"
            liveActivity.update(isConnected: false, statusText: "重连失败", transportLabel: transportSummary)
            return
        }

        let delay = reconnectDelays[min(reconnectAttempt, reconnectDelays.count - 1)]
        reconnectAttempt += 1
        isReconnecting = true
        statusMessage = "\(lastError)\n将在 \(delay)s 后自动重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts))..."
        DiagnosticLog.shared.log(.warn, category: "Reconnect", "将在 \(delay)s 后自动重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts))")

        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, !userInitiatedDisconnect else { return }
            activeEndpointIndex = 0
            connectCandidate(at: 0)
        }
    }

    private func updateDesktopSize(width: Int, height: Int) {
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        camera.desktopSize = size
        pointer.desktopSize = size
        displayReconciler.updateActualServerSize(width: width, height: height)
    }

    private func isAuthenticationFailure(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("authentication")
            || lower.contains("logon")
            || lower.contains("password")
            || lower.contains("credentials")
            || lower.contains("0x00020009")
            || lower.contains("0x00020014")
    }
}
