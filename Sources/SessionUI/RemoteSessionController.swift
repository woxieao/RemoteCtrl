import CoreGraphics
import Foundation
import Observation
import UIKit

/// Single coordination root for an active remote session.
/// Owns connection lifecycle, automatic reconnection, exact viewport-matched resolution sizing,
/// network monitoring, event routing, and input controllers.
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

    private let netWatcher = NetworkPathWatcher()
    private var activeEndpointIndex: Int = 0
    private var userInitiatedDisconnect: Bool = false
    private var hasEverConnected: Bool = false
    private var hasStartedInitialConnect: Bool = false
    private var lastViewportSize: CGSize = .zero
    private var lastDisplayScale: CGFloat = 2.0
    private var lastRequestedRemoteSize: CGSize = .zero
    private var resizeDebounceTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?

    private let maxAutoReconnectAttempts = 6
    private let reconnectDelays: [Int] = [1, 2, 4, 8, 12, 15]

    public init(profile: HostProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
        self.activeEngine = RemoteEngineFactory.makeEngine(for: profile.protocolKind)
        self.keyboard = KeyboardController(os: profile.effectiveKeyboardOS)
        self.deck = InputDeckController(
            initialMode: profile.protocolKind.category == .terminalShell ? .keyboard : .trackpad
        )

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
        }
        keyboard.attach(engine: activeEngine)

        keyboard.onToggleIME = { [weak self] in
            self?.deck.toggleIME()
        }

        pointer.onPositionUpdated = { [weak self] point in
            self?.focusEngine.recordPointerMove(point)
        }

        pointer.onShortLeftClick = { [weak self] _ in
            guard let self else { return }
            self.deck.handleShortLeftClick(pointerKind: self.focusEngine.pointerKind)
        }

        HapticFeedback.prepareAll()
    }

    // MARK: - Viewport Sizing (Exact Full-Screen Aspect Match)

    public func updateViewportSize(_ size: CGSize, displayScale: CGFloat) {
        guard size.width > 40, size.height > 40 else { return }
        let changed = abs(size.width - lastViewportSize.width) > 4 || abs(size.height - lastViewportSize.height) > 4
        lastViewportSize = size
        lastDisplayScale = max(displayScale, 1.0)

        if !hasStartedInitialConnect {
            hasStartedInitialConnect = true
            connectCandidate(at: 0)
            return
        }

        if changed && isConnected {
            scheduleDisplayResize(for: size, displayScale: lastDisplayScale)
        }
    }

    /// Computes an even-dimension desktop resolution matching the exact aspect ratio of the visible viewport
    /// so the remote desktop fills 100% of the screen edge-to-edge with zero black bars.
    private func computeMatchedResolution(for viewportSize: CGSize, displayScale: CGFloat) -> (width: UInt32, height: UInt32, scaleFactor: UInt32) {
        guard viewportSize.width > 40, viewportSize.height > 40 else {
            return (profile.desktopWidth, profile.desktopHeight, 150)
        }

        let effScale = min(displayScale, 2.0)
        var rawW = viewportSize.width * effScale
        var rawH = viewportSize.height * effScale

        // Cap long edge to keep AVC444 crisp & fluid without excess bandwidth/memory
        let maxLongEdge: CGFloat = 2200
        let minLongEdge: CGFloat = 1280
        let longEdge = max(rawW, rawH)
        if longEdge > maxLongEdge {
            let factor = maxLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        } else if longEdge < minLongEdge {
            let factor = minLongEdge / longEdge
            rawW *= factor
            rawH *= factor
        }

        let w = UInt32(max(640, min(3840, (Int(rawW.rounded()) / 2) * 2)))
        let h = UInt32(max(480, min(2400, (Int(rawH.rounded()) / 2) * 2)))
        // Use 150% DPI scaling on phone-sized viewports so Windows UI text stays comfortable to read & click
        let scaleFactor: UInt32 = min(viewportSize.width, viewportSize.height) < 520 ? 150 : 125
        return (w, h, scaleFactor)
    }

    // MARK: - Lifecycle & Auto-Reconnect

    public func startSessionLoop() async {
        UIApplication.shared.isIdleTimerDisabled = true
        userInitiatedDisconnect = false

        // Give SwiftUI 120ms for GeometryReader to report exact viewport size before first connect
        if !hasStartedInitialConnect {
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

    public func handleScenePhaseActive() {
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
        resizeDebounceTask?.cancel()
        resizeDebounceTask = nil
        pointer.releaseAllButtons()
        keyboard.releaseAllModifiers()
        posture.stopObservers()
        netWatcher.stop()
        activeEngine.base.disconnect()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    public func resetViewportOverview() {
        camera.resetOverview()
        HapticFeedback.modeSwitch()
    }

    private func scheduleDisplayResize(for size: CGSize, displayScale: CGFloat) {
        guard isConnected,
              case let .graphical(graphEngine) = activeEngine,
              graphEngine.capabilities.contains(.dynamicResize) else { return }

        resizeDebounceTask?.cancel()
        resizeDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, isConnected else { return }
            let target = computeMatchedResolution(for: size, displayScale: displayScale)
            let targetCG = CGSize(width: CGFloat(target.width), height: CGFloat(target.height))
            guard abs(targetCG.width - lastRequestedRemoteSize.width) > 8
                    || abs(targetCG.height - lastRequestedRemoteSize.height) > 8 else { return }
            lastRequestedRemoteSize = targetCG
            DiagnosticLog.shared.log(.info, category: "Display", "请求自适应分辨率 -> \(target.width)x\(target.height) @\(target.scaleFactor)%")
            graphEngine.requestResize(width: target.width, height: target.height, scaleFactor: target.scaleFactor)
        }
    }

    // MARK: - Event Handling

    private func connectCandidate(at index: Int) {
        let endpoints = profile.candidateEndpoints
        guard index < endpoints.count else {
            scheduleAutoReconnect(lastError: "无法连接到主机，请检查网络")
            return
        }
        let target = endpoints[index]
        let matched = computeMatchedResolution(for: lastViewportSize, displayScale: lastDisplayScale)
        lastRequestedRemoteSize = CGSize(width: CGFloat(matched.width), height: CGFloat(matched.height))

        var effectiveProfile = profile
        effectiveProfile.desktopWidth = matched.width
        effectiveProfile.desktopHeight = matched.height

        statusMessage = reconnectAttempt > 0
            ? "正在重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts)) \(target.displayAddress)..."
            : "正在连接 \(target.displayAddress)..."
        DiagnosticLog.shared.log(
            .info,
            category: profile.protocolKind.shortTag,
            "尝试连接[\(index)]: \(target.displayAddress) (\(matched.width)x\(matched.height))"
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

            // If viewport geometry changed while handshake was in flight, sync resolution immediately
            if lastViewportSize.width > 40 {
                scheduleDisplayResize(for: lastViewportSize, displayScale: lastDisplayScale)
            }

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
        pointer.releaseAllButtons()

        guard !userInitiatedDisconnect else {
            statusMessage = "已断开连接"
            return
        }

        let reason = error ?? "远程连接中断"
        DiagnosticLog.shared.log(.error, category: profile.protocolKind.shortTag, "连接断开(wasConnected=\(wasConnected)): \(reason)")

        // Try fallback address first if configured
        let nextIndex = activeEndpointIndex + 1
        if nextIndex < profile.candidateEndpoints.count {
            activeEndpointIndex = nextIndex
            connectCandidate(at: nextIndex)
            return
        }

        // Do not auto-retry authentication failures (avoids Windows account lockout)
        if isAuthenticationFailure(reason) {
            isReconnecting = false
            statusMessage = reason
            return
        }

        // Auto-reconnect on unexpected mid-session drop or transient network hiccup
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
            return
        }

        reconnectAttempt += 1
        isReconnecting = true
        let delay = reconnectDelays[min(reconnectAttempt - 1, reconnectDelays.count - 1)]
        DiagnosticLog.shared.log(.warn, category: "Reconnect", "将在 \(delay)s 后自动重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts))")

        reconnectTask?.cancel()
        reconnectTask = Task {
            for remaining in stride(from: delay, through: 1, by: -1) {
                guard !Task.isCancelled, !userInitiatedDisconnect else { return }
                statusMessage = "\(lastError)\n\(remaining) 秒后自动重连 (\(reconnectAttempt)/\(maxAutoReconnectAttempts))..."
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled, !userInitiatedDisconnect else { return }
            activeEndpointIndex = 0
            connectCandidate(at: 0)
        }
    }

    private func isAuthenticationFailure(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("0x00020009")
            || lower.contains("0x00020014")
            || lower.contains("logon_failure")
            || lower.contains("authentication_failed")
            || lower.contains("密码验证失败")
    }

    private func updateDesktopSize(width: Int, height: Int) {
        let size = CGSize(width: max(1, width), height: max(1, height))
        camera.desktopSize = size
        pointer.desktopSize = size
    }
}
