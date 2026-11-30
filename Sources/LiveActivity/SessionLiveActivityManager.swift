import ActivityKit
import Foundation
import UIKit

/// Manages the App Store-compliant Dynamic Island / Lock Screen Live Activity and standard
/// 30-second iOS background grace task for an active remote desktop session.
@MainActor
public final class SessionLiveActivityManager {
    private static let backgroundGraceStaleInterval: TimeInterval = 40
    private static let suspendedPausedStaleInterval: TimeInterval = 600

    private var activityID: String?
    private var lastState: SessionLiveActivityAttributes.ContentState?
    private var generation: UInt64 = 0
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    public init() {}

    public func start(
        hostName: String,
        address: String,
        protocolTag: String,
        isConnected: Bool,
        statusText: String,
        transportLabel: String
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        generation &+= 1
        let currentGen = generation

        let attributes = SessionLiveActivityAttributes(
            hostName: hostName,
            address: address,
            protocolTag: protocolTag
        )
        let state = SessionLiveActivityAttributes.ContentState(
            isConnected: isConnected,
            statusText: statusText,
            transportLabel: transportLabel
        )
        lastState = state

        Task { [weak self] in
            let result = await Self.restartActivity(attributes: attributes, state: state, staleDate: nil)
            guard let self else {
                if case let .success(createdID) = result {
                    await Self.endActivity(id: createdID)
                }
                return
            }
            guard self.generation == currentGen else {
                if case let .success(createdID) = result {
                    await Self.endActivity(id: createdID)
                }
                return
            }
            switch result {
            case let .success(id):
                self.activityID = id
                if let latest = self.lastState, latest != state {
                    await Self.updateActivity(id: id, state: latest, staleDate: nil)
                }
            case let .failure(error):
                DiagnosticLog.shared.log(.warn, category: "LiveActivity", "灵动岛启动失败: \(error.localizedDescription)")
            }
        }
    }

    public func update(isConnected: Bool, statusText: String, transportLabel: String) {
        let state = SessionLiveActivityAttributes.ContentState(
            isConnected: isConnected,
            statusText: statusText,
            transportLabel: transportLabel
        )
        lastState = state
        guard let id = activityID else { return }
        Task {
            await Self.updateActivity(id: id, state: state, staleDate: nil)
        }
    }

    public func end() {
        generation &+= 1
        endBackgroundGracePeriod(restoreLiveStaleDate: false)
        activityID = nil
        lastState = nil
        Task {
            await Self.endAllActivities()
        }
    }

    // MARK: - App Lifecycle Cleanup (Cold Launch & Termination)

    /// Removes any orphaned Live Activities left behind after an unexpected crash or OS termination.
    public static func cleanupOrphanedActivities() {
        Task.detached(priority: .utility) {
            await Self.endAllActivities()
        }
    }

    /// Synchronously waits (up to `timeout`) for all Live Activities to end during `applicationWillTerminate`.
    /// Runs `endAllActivities()` on a detached task so waiting on the main thread cannot deadlock `@MainActor`.
    public static func endAllActivitiesSynchronously(timeout: TimeInterval = 1.8) {
        guard !Activity<SessionLiveActivityAttributes>.activities.isEmpty else { return }
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await Self.endAllActivities()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + timeout)
    }

    // MARK: - App Store-Compliant Standard Background Grace Period (~30s)

    public func beginBackgroundGracePeriod() {
        if let id = activityID, let current = lastState {
            let staleDate = Date().addingTimeInterval(Self.backgroundGraceStaleInterval)
            Task {
                await Self.updateActivity(id: id, state: current, staleDate: staleDate)
            }
        }

        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "DuoRDPKeepAlive") { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleBackgroundGraceExpired()
            }
        }
    }

    public func endBackgroundGracePeriod() {
        endBackgroundGracePeriod(restoreLiveStaleDate: true)
    }

    private func endBackgroundGracePeriod(restoreLiveStaleDate: Bool) {
        if backgroundTaskID != .invalid {
            let id = backgroundTaskID
            backgroundTaskID = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }
        if restoreLiveStaleDate, let id = activityID, let current = lastState {
            Task {
                await Self.updateActivity(id: id, state: current, staleDate: nil)
            }
        }
    }

    private func handleBackgroundGraceExpired() {
        if let id = activityID {
            let transport = lastState?.transportLabel ?? ""
            let pausedState = SessionLiveActivityAttributes.ContentState(
                isConnected: false,
                statusText: L10n.t(
                    zh: "后台已暂停 · 轻点重连",
                    en: "Paused in Background · Tap to Reconnect",
                    ja: "一時停止中 · タップして再接続",
                    ko: "백그라운드 일시정지 · 탭하여 재연결"
                ),
                transportLabel: transport
            )
            lastState = pausedState
            let staleDate = Date().addingTimeInterval(Self.suspendedPausedStaleInterval)
            let taskIDToEnd = backgroundTaskID
            backgroundTaskID = .invalid
            Task {
                await Self.updateActivity(id: id, state: pausedState, staleDate: staleDate)
                if taskIDToEnd != .invalid {
                    UIApplication.shared.endBackgroundTask(taskIDToEnd)
                }
            }
        } else {
            endBackgroundGracePeriod(restoreLiveStaleDate: false)
        }
    }

    // MARK: - Nonisolated ActivityKit Operations (Swift 6 Region-Safe)

    private nonisolated static func restartActivity(
        attributes: SessionLiveActivityAttributes,
        state: SessionLiveActivityAttributes.ContentState,
        staleDate: Date?
    ) async -> Result<String, Error> {
        await endAllActivities()
        do {
            let content = ActivityContent(state: state, staleDate: staleDate)
            let created = try Activity.request(attributes: attributes, content: content, pushType: nil)
            return .success(created.id)
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func updateActivity(
        id: String,
        state: SessionLiveActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        for act in Activity<SessionLiveActivityAttributes>.activities where act.id == id {
            await act.update(content)
        }
    }

    private nonisolated static func endActivity(id: String) async {
        for act in Activity<SessionLiveActivityAttributes>.activities where act.id == id {
            await act.end(nil, dismissalPolicy: .immediate)
        }
    }

    private nonisolated static func endAllActivities() async {
        for remaining in Activity<SessionLiveActivityAttributes>.activities {
            await remaining.end(nil, dismissalPolicy: .immediate)
        }
    }
}
