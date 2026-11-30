import CoreGraphics
import Foundation
import Observation
import SwiftUI
import UIKit

/// Single coordination root for an active remote session.
/// Owns connection lifecycle, automatic reconnection, Desired-vs-Actual display resolution convergence,
/// Dynamic Island Live Activity, network monitoring, event routing, and private input/posture subcontrollers.
@MainActor
@Observable
public final class RemoteSessionController {
    struct UIKitBridges {
        let camera: ViewportCamera
        let frameCoordinator: MetalFrameCoordinator
        let pointer: PointerController
        let keyboard: KeyboardController
        let terminalCoordinator: SSHTerminalCoordinator
    }

    public let profile: HostProfile
    public let credentials: ConnectionCredentials

    private let activeEngine: ActiveSessionEngine
    private let camera = ViewportCamera()
    private let frameCoordinator = MetalFrameCoordinator()
    private let terminalCoordinator = SSHTerminalCoordinator()
    private let posture = DevicePostureCoordinator()
    private let pointer = PointerController()
    private let keyboard: KeyboardController
    private let deck: InputDeckController

    public var showDebugHUD: Bool = false

    public private(set) var isConnected: Bool = false
    public private(set) var isConnecting: Bool = true
    public private(set) var isReconnecting: Bool = false
    public private(set) var reconnectAttempt: Int = 0
    public private(set) var statusMessage: String = L10n.t(zh: "正在连接...", en: "Connecting...", ja: "接続中...", ko: "연결 중...")
    public private(set) var transportSummary: String = L10n.t(zh: "连接中", en: "Connecting", ja: "接続中", ko: "연결 중")
    /// True when the local iPhone pasteboard contains unsynced text (checked via zero-popup `changeCount` + `hasStrings`).
    public private(set) var hasPendingLocalClipboardText: Bool = false

    private let displayReconciler = DisplayViewportReconciler()
    private let netWatcher = NetworkPathWatcher()
    private let liveActivity = SessionLiveActivityManager()
    private var reconnectPolicy: ReconnectPolicy
    private var lastSyncedPasteboardChangeCount: Int = -1
    private var userInitiatedDisconnect: Bool = false
    private var hasStartedInitialConnect: Bool = false
    private var reconnectTask: Task<Void, Never>?

    public init(profile: HostProfile, credentials: ConnectionCredentials) {
        self.profile = profile
        self.credentials = credentials
        self.activeEngine = RemoteEngineFactory.makeEngine(for: profile.protocolKind)
        self.keyboard = KeyboardController(os: profile.effectiveKeyboardOS)
        self.deck = InputDeckController(initialMode: .unifiedDeck)
        self.reconnectPolicy = ReconnectPolicy(endpoints: profile.candidateEndpoints)

        wireSubcontrollers()
    }

    var bridges: UIKitBridges {
        UIKitBridges(
            camera: camera,
            frameCoordinator: frameCoordinator,
            pointer: pointer,
            keyboard: keyboard,
            terminalCoordinator: terminalCoordinator
        )
    }

    // MARK: - Read-Only Session & Subcontroller Projections

    public var isGraphical: Bool {
        profile.protocolKind.category == .graphicalDesktop
    }

    public var layoutProfile: AdaptiveLayoutProfile {
        posture.layoutProfile
    }

    public var hingeAngleDegrees: Double? {
        posture.hingeAngleDegrees
    }

    public var isConsoleDrawerExpanded: Bool {
        posture.consoleDrawerExpanded
    }

    public var desktopSize: CGSize {
        camera.desktopSize
    }

    public var renderedFPS: Double {
        frameCoordinator.renderedFPS
    }

    public var deckMode: InputDeckMode {
        deck.mode
    }

    public var isTrackpadLocked: Bool {
        deck.isTrackpadLocked
    }

    public var isSystemKeyboardActive: Bool {
        deck.isSystemKeyboardActive
    }

    public var pointerMode: PointerInputMode {
        pointer.mode
    }

    public var isDragLockEnabled: Bool {
        pointer.dragLockEnabled
    }

    public var keyboardOS: RemoteKeyboardOS {
        keyboard.activeOS
    }

    public var keyboardDensityMode: KeyboardDensityMode {
        keyboard.densityMode
    }

    public var isWindowSwitcherActive: Bool {
        keyboard.isWindowSwitcherActive
    }

    public var quickActions: [KeyboardQuickAction] {
        keyboard.layout.makeQuickActions()
    }

    // MARK: - View Intent API

    public func expandDeck() {
        deck.showUnifiedDeck(lockTrackpad: false)
        applyPostureMutation {
            posture.toggleConsoleDrawer()
        }
    }

    public func collapseDeck() {
        deck.showUnifiedDeck(lockTrackpad: false)
        applyPostureMutation {
            posture.setConsoleDrawerExpanded(false)
        }
    }

    public func showKeyboardDeck() {
        deck.showUnifiedDeck(lockTrackpad: false)
    }

    public func setConsoleDrawerExpanded(_ expanded: Bool) {
        applyPostureMutation {
            posture.setConsoleDrawerExpanded(expanded)
        }
    }

    public func toggleTrackpad() {
        deck.toggleTrackpadLock()
    }

    public func toggleSystemKeyboard() {
        deck.toggleSystemKeyboard()
    }

    public func handleSystemKeyboardDismissed() {
        deck.handleSystemKeyboardDismissed()
    }

    public func setPointerMode(_ mode: PointerInputMode) {
        pointer.setMode(mode)
    }

    public func togglePointerMode() {
        pointer.toggleMode()
    }

    public func toggleDragLock() {
        pointer.toggleDragLock()
    }

    public func setKeyboardOS(_ os: RemoteKeyboardOS) {
        keyboard.setOS(os)
    }

    public func setKeyboardDensityMode(_ mode: KeyboardDensityMode) {
        keyboard.setDensityMode(mode)
    }

    public func toggleKeyboardDensityMode() {
        keyboard.toggleDensityMode()
    }

    public func performShortcut(_ shortcut: RemoteShortcut) {
        keyboard.perform(shortcut)
    }

    public func triggerQuickAction(_ action: KeyboardQuickAction) {
        keyboard.triggerQuickAction(action)
    }

    public func handleViewportTap(at remotePoint: CGPoint) {
        if keyboard.isWindowSwitcherActive {
            pointer.directTap(at: remotePoint)
            keyboard.perform(.windowSwitchEnd)
            return
        }
        if keyboard.hasActivePointerModifier {
            keyboard.performWithPointerModifiers {
                pointer.directTap(at: remotePoint)
            }
            return
        }
        pointer.handleViewportTap(at: remotePoint)
    }

    public func resetViewport() {
        camera.resetOverview()
        HapticFeedback.modeSwitch()
    }

    public func updateGeometry(
        containerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?,
        divisions: [CGRect]
    ) {
        applyPostureMutation {
            posture.updateGeometry(
                containerSize: containerSize,
                safeAreaInsets: safeAreaInsets,
                horizontalSizeClass: horizontalSizeClass,
                verticalSizeClass: verticalSizeClass,
                divisions: divisions
            )
        }
    }

    @available(iOS 27.1, *)
    public func updateHinge(_ hinge: DeviceHinge?) {
        applyPostureMutation {
            posture.updateHinge(hinge)
        }
    }

    public func splitMetrics(for containerSize: CGSize, divisions: [CGRect]) -> PostureSplitMetrics {
        posture.splitMetrics(for: containerSize, divisions: divisions)
    }

    private func applyPostureMutation(_ mutate: () -> Void) {
        let wasDocked = posture.layoutProfile.isConsoleDocked
        mutate()
        if posture.layoutProfile.isConsoleDocked != wasDocked {
            camera.resetOverview()
        }
    }

    private func wireSubcontrollers() {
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
        keyboard.attach(engine: activeEngine.base)

        HapticFeedback.prepareAll()
    }

    // MARK: - Single-Source Viewport Sizing (Desired-vs-Actual Reconciler)

    public func updateViewportSize(_ size: CGSize, displayScale: CGFloat) {
        displayReconciler.updateViewport(size: size, displayScale: displayScale)
    }

    public func resizeTerminal(columns: Int, rows: Int) {
        guard case let .terminal(term) = activeEngine else { return }
        term.resizeTerminal(columns: columns, rows: rows)
    }

    public func sendRawTerminalData(_ data: Data) {
        guard case let .terminal(term) = activeEngine else { return }
        term.sendRaw(data)
    }

    public func updateTerminalTitle(_ title: String) {
        transportSummary = "SSH · \(title)"
    }

    public func receiveRemoteClipboardText(_ text: String) {
        guard profile.enableClipboard, !text.isEmpty else { return }
        UIPasteboard.general.string = text
        lastSyncedPasteboardChangeCount = UIPasteboard.general.changeCount
        hasPendingLocalClipboardText = false
        DiagnosticLog.shared.log(.info, category: "Clipboard", "已同步远端剪贴板到本机 (\(text.count) 字符)")
    }

    // MARK: - Lifecycle, Live Activity & Auto-Reconnect

    public func startSessionLoop() async {
        UIApplication.shared.isIdleTimerDisabled = true
        userInitiatedDisconnect = false
        refreshLocalClipboardIndicator()

        liveActivity.start(
            hostName: profile.name,
            address: profile.primaryEndpoint?.displayAddress ?? profile.address,
            protocolTag: profile.protocolKind.shortTag,
            isConnected: false,
            statusText: L10n.t(zh: "正在连接...", en: "Connecting...", ja: "接続中...", ko: "연결 중..."),
            transportLabel: profile.protocolKind.shortTag
        )

        if !hasStartedInitialConnect {
            try? await Task.sleep(for: .milliseconds(120))
            if !hasStartedInitialConnect {
                hasStartedInitialConnect = true
                executeReconnectAction(reconnectPolicy.beginConnect(), lastErrorMessage: nil)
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
        refreshLocalClipboardIndicator()
        guard !userInitiatedDisconnect, !isConnected, hasStartedInitialConnect else { return }
        DiagnosticLog.shared.log(.info, category: "Session", "回到前台检测到断线 -> 立即自动重连")
        reconnectNow()
    }

    // MARK: - Bidirectional Zero-Popup Clipboard Sync

    private func refreshLocalClipboardIndicator() {
        guard profile.enableClipboard else {
            hasPendingLocalClipboardText = false
            return
        }
        let pb = UIPasteboard.general
        if pb.changeCount != lastSyncedPasteboardChangeCount && pb.hasStrings {
            hasPendingLocalClipboardText = true
        } else if !pb.hasStrings {
            hasPendingLocalClipboardText = false
        }
    }

    public func pasteFromLocalDevice(_ text: String) {
        guard !text.isEmpty else { return }
        lastSyncedPasteboardChangeCount = UIPasteboard.general.changeCount
        hasPendingLocalClipboardText = false
        HapticFeedback.keyTap()

        switch activeEngine {
        case let .graphical(graph):
            if profile.enableClipboard && graph.capabilities.contains(.clipboardSync) {
                graph.sendClipboardText(text)
                DiagnosticLog.shared.log(.info, category: "Clipboard", "已同步本机剪贴板到远端 (\(text.count) 字符) 并执行粘贴")
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(95))
                    guard self.isConnected else { return }
                    self.keyboard.perform(.paste)
                }
            } else {
                graph.send([.text(text)])
            }

        case let .terminal(term):
            term.send([.text(text)])
        }
    }

    public func reconnectNow() {
        guard !userInitiatedDisconnect else { return }
        reconnectTask?.cancel()
        reconnectTask = nil
        isReconnecting = true
        executeReconnectAction(reconnectPolicy.beginConnect(), lastErrorMessage: nil)
    }

    public func disconnect() {
        userInitiatedDisconnect = true
        reconnectTask?.cancel()
        reconnectTask = nil
        displayReconciler.markDisconnected()
        pointer.releaseAllButtons()
        keyboard.releaseAllKeys()
        netWatcher.stop()
        liveActivity.end()
        activeEngine.base.disconnect()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: - Connection & Reconnect Execution

    private func connectEndpoint(_ target: EndpointTarget, index: Int) {
        let matched = displayReconciler.initialConnectionTarget(
            fallbackWidth: profile.desktopWidth,
            fallbackHeight: profile.desktopHeight
        )
        let maxAttempts = reconnectPolicy.maxAttempts

        isConnecting = true
        statusMessage = reconnectAttempt > 0
            ? L10n.t(
                zh: "正在重连 (\(reconnectAttempt)/\(maxAttempts)) \(target.displayAddress)...",
                en: "Reconnecting (\(reconnectAttempt)/\(maxAttempts)) \(target.displayAddress)..."
            )
            : L10n.t(
                zh: "正在连接 \(target.displayAddress)...",
                en: "Connecting to \(target.displayAddress)..."
            )
        DiagnosticLog.shared.log(
            .info,
            category: profile.protocolKind.shortTag,
            "尝试连接[\(index)]: \(target.displayAddress) (\(matched.width)x\(matched.height) @\(matched.scaleFactor)%)"
        )
        liveActivity.update(
            isConnected: false,
            statusText: reconnectAttempt > 0
                ? L10n.t(zh: "重连中 (\(reconnectAttempt)/\(maxAttempts))", en: "Reconnecting (\(reconnectAttempt)/\(maxAttempts))")
                : L10n.t(zh: "正在连接...", en: "Connecting...", ja: "接続中...", ko: "연결 중..."),
            transportLabel: profile.protocolKind.shortTag
        )
        activeEngine.base.connect(ConnectRequest(
            endpoint: target,
            credentials: credentials,
            sshAuthMethod: profile.sshAuthMethod,
            desktopWidth: matched.width,
            desktopHeight: matched.height,
            enableClipboard: profile.enableClipboard,
            codec: profile.codecPreference,
            transport: profile.transportPreference
        ))
    }

    private func handleGraphicalEvent(_ event: GraphicalSessionEvent) {
        switch event {
        case let .connected(width, height, transport):
            isConnected = true
            isConnecting = false
            isReconnecting = false
            reconnectPolicy.markConnected()
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            transportSummary = transport
            updateDesktopSize(width: width, height: height)
            camera.resetOverview()
            DiagnosticLog.shared.log(.info, category: profile.protocolKind.shortTag, "已连接 \(width)x\(height) (\(transport))")
            liveActivity.update(
                isConnected: true,
                statusText: L10n.t(zh: "已连接", en: "Connected", ja: "接続済み", ko: "연결됨"),
                transportLabel: transport
            )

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
            frameCoordinator.uploadFrame(packet)

        case let .pointerShape(packet):
            frameCoordinator.uploadPointer(packet)

        case let .pointerMoved(x, y):
            pointer.syncRemotePositionFromServer(CGPoint(x: x, y: y))

        case let .clipboardReceived(text):
            receiveRemoteClipboardText(text)

        case let .log(level, message):
            DiagnosticLog.shared.log(level, category: profile.protocolKind.shortTag, message)
        }
    }

    private func handleTerminalEvent(_ event: TerminalSessionEvent) {
        switch event {
        case let .connected(banner):
            isConnected = true
            isConnecting = false
            isReconnecting = false
            reconnectPolicy.markConnected()
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            transportSummary = "SSH · \(banner)"
            DiagnosticLog.shared.log(.info, category: "SSH", "已连接: \(banner)")
            liveActivity.update(
                isConnected: true,
                statusText: L10n.t(zh: "已连接", en: "Connected", ja: "接続済み", ko: "연결됨"),
                transportLabel: "SSH"
            )

        case let .disconnected(error):
            handleDisconnect(error)

        case let .output(data):
            terminalCoordinator.feed(data)

        case let .log(level, message):
            DiagnosticLog.shared.log(level, category: "SSH", message)
        }
    }

    private func handleDisconnect(_ error: SessionError?) {
        let wasConnected = isConnected
        isConnected = false
        isConnecting = false
        displayReconciler.markDisconnected()
        pointer.releaseAllButtons()
        keyboard.releaseAllKeys()

        guard !userInitiatedDisconnect else {
            statusMessage = L10n.t(zh: "已断开连接", en: "Disconnected", ja: "切断しました", ko: "연결 해제됨")
            return
        }

        let reason = error?.message ?? L10n.t(
            zh: "远程连接中断",
            en: "Connection interrupted",
            ja: "接続が中断されました",
            ko: "연결이 중단되었습니다"
        )
        DiagnosticLog.shared.log(.error, category: profile.protocolKind.shortTag, "连接断开(wasConnected=\(wasConnected)): \(reason)")
        liveActivity.update(
            isConnected: false,
            statusText: L10n.t(
                zh: "已断开，准备重连",
                en: "Disconnected · Reconnecting",
                ja: "切断 · 再接続準備中",
                ko: "연결 끊김 · 재연결 준비 중"
            ),
            transportLabel: transportSummary
        )

        let action = reconnectPolicy.handleDisconnect(error: error)
        reconnectAttempt = reconnectPolicy.reconnectAttempt
        executeReconnectAction(action, lastErrorMessage: reason)
    }

    private func executeReconnectAction(_ action: ReconnectAction, lastErrorMessage: String?) {
        guard !userInitiatedDisconnect else { return }

        switch action {
        case let .connectEndpoint(index, target):
            connectEndpoint(target, index: index)

        case let .waitAndRetry(delay, attempt, maxAttempts):
            isReconnecting = true
            let prefix = lastErrorMessage.map { "\($0)\n" } ?? ""
            statusMessage = L10n.t(
                zh: "\(prefix)将在 \(delay)s 后自动重连 (\(attempt)/\(maxAttempts))...",
                en: "\(prefix)Reconnecting in \(delay)s (\(attempt)/\(maxAttempts))..."
            )
            DiagnosticLog.shared.log(.warn, category: "Reconnect", "将在 \(delay)s 后自动重连 (\(attempt)/\(maxAttempts))")

            reconnectTask?.cancel()
            reconnectTask = Task {
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, !userInitiatedDisconnect else { return }
                executeReconnectAction(reconnectPolicy.beginConnect(), lastErrorMessage: nil)
            }

        case let .stop(stopReason):
            isReconnecting = false
            switch stopReason {
            case .authenticationFailed:
                statusMessage = lastErrorMessage ?? L10n.t(
                    zh: "身份验证失败",
                    en: "Authentication failed",
                    ja: "認証に失敗しました",
                    ko: "인증 실패"
                )
                liveActivity.update(
                    isConnected: false,
                    statusText: L10n.t(zh: "验证失败", en: "Auth Failed", ja: "認証失敗", ko: "인증 실패"),
                    transportLabel: transportSummary
                )
            case .exhaustedAttempts:
                let zhSuffix = lastErrorMessage.map { "：\n\($0)" } ?? ""
                let enSuffix = lastErrorMessage.map { ":\n\($0)" } ?? ""
                statusMessage = L10n.t(
                    zh: "已尝试重连 \(reconnectPolicy.maxAttempts) 次失败\(zhSuffix)",
                    en: "Reconnect failed after \(reconnectPolicy.maxAttempts) attempts\(enSuffix)"
                )
                liveActivity.update(
                    isConnected: false,
                    statusText: L10n.t(zh: "重连失败", en: "Reconnect Failed", ja: "再接続失敗", ko: "재연결 실패"),
                    transportLabel: transportSummary
                )
            case .noEndpoints:
                statusMessage = L10n.t(zh: "未配置有效主机地址", en: "No valid host address configured")
                liveActivity.update(
                    isConnected: false,
                    statusText: L10n.t(zh: "连接失败", en: "Connection Failed", ja: "接続失敗", ko: "연결 실패"),
                    transportLabel: transportSummary
                )
            }
        }
    }

    private func updateDesktopSize(width: Int, height: Int) {
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        camera.desktopSize = size
        pointer.desktopSize = size
        displayReconciler.updateActualServerSize(width: width, height: height)
    }
}
