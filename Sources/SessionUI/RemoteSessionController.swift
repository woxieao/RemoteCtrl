import CoreGraphics
import Foundation
import Observation
import UIKit

/// Single coordination root for an active remote session.
/// Owns connection lifecycle, network reconnection, event routing, and input controllers
/// so `RemoteSessionView` remains a pure declarative layout shell.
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
    public private(set) var statusMessage: String = "正在连接..."
    public private(set) var transportSummary: String = "连接中"

    private let netWatcher = NetworkPathWatcher()
    private var activeEndpointIndex: Int = 0
    private var resizeDebounceTask: Task<Void, Never>?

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

    // MARK: - Lifecycle

    public func startSessionLoop() async {
        activeEndpointIndex = 0
        connectCandidate(at: 0)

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
            if status.isSatisfied && !isConnected {
                activeEndpointIndex = 0
                connectCandidate(at: 0)
            }
        }
    }

    public func disconnect() {
        resizeDebounceTask?.cancel()
        pointer.releaseAllButtons()
        keyboard.releaseAllModifiers()
        posture.stopObservers()
        netWatcher.stop()
        activeEngine.base.disconnect()
    }

    public func resetViewportOverview() {
        camera.resetOverview()
        HapticFeedback.modeSwitch()
    }

    public func scheduleDisplayResizeIfNeeded(for size: CGSize, displayScale: CGFloat) {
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

    // MARK: - Event Handling

    private func connectCandidate(at index: Int) {
        let endpoints = profile.candidateEndpoints
        guard index < endpoints.count else {
            statusMessage = "无法连接到主机，请检查地址与网络"
            return
        }
        let target = endpoints[index]
        statusMessage = "正在连接 \(target.displayAddress)..."
        DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "尝试连接[\(index)]: \(target.displayAddress)")
        activeEngine.base.connect(profile: profile, endpoint: target, credentials: credentials)
    }

    private func handleGraphicalEvent(_ event: GraphicalSessionEvent) {
        switch event {
        case let .connected(width, height, transport):
            isConnected = true
            transportSummary = transport
            updateDesktopSize(width: width, height: height)
            camera.resetOverview()
            DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "已连接 \(width)x\(height) (\(transport))")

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
        isConnected = false
        pointer.releaseAllButtons()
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

    private func updateDesktopSize(width: Int, height: Int) {
        let size = CGSize(width: max(1, width), height: max(1, height))
        camera.desktopSize = size
        pointer.desktopSize = size
    }
}
