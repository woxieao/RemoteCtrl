import ActivityKit
import Foundation
import UIKit

/// Manages the App Store-compliant Dynamic Island / Lock Screen Live Activity and standard
/// 30-second iOS background grace task for an active remote desktop session.
@MainActor
public final class SessionLiveActivityManager {
    private var activityID: String?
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

        Task { [weak self] in
            let result = await Self.restartActivity(attributes: attributes, state: state)
            switch result {
            case let .success(id):
                self?.activityID = id
            case let .failure(error):
                DiagnosticLog.shared.log(.warn, category: "LiveActivity", "灵动岛启动失败: \(error.localizedDescription)")
            }
        }
    }

    public func update(isConnected: Bool, statusText: String, transportLabel: String) {
        guard let id = activityID else { return }
        let state = SessionLiveActivityAttributes.ContentState(
            isConnected: isConnected,
            statusText: statusText,
            transportLabel: transportLabel
        )
        Task {
            await Self.updateActivity(id: id, state: state)
        }
    }

    public func end() {
        endBackgroundGracePeriod()
        activityID = nil
        Task {
            await Self.endAllActivities()
        }
    }

    // MARK: - App Store-Compliant Standard Background Grace Period (~30s)

    public func beginBackgroundGracePeriod() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "DuoRDPKeepAlive") { [weak self] in
            Task { @MainActor [weak self] in
                self?.endBackgroundGracePeriod()
            }
        }
    }

    public func endBackgroundGracePeriod() {
        guard backgroundTaskID != .invalid else { return }
        let id = backgroundTaskID
        backgroundTaskID = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    // MARK: - Nonisolated ActivityKit Operations (Swift 6 Region-Safe)

    private nonisolated static func restartActivity(
        attributes: SessionLiveActivityAttributes,
        state: SessionLiveActivityAttributes.ContentState
    ) async -> Result<String, Error> {
        for existing in Activity<SessionLiveActivityAttributes>.activities {
            await existing.end(nil, dismissalPolicy: .immediate)
        }
        do {
            let content = ActivityContent(state: state, staleDate: nil)
            let created = try Activity.request(attributes: attributes, content: content, pushType: nil)
            return .success(created.id)
        } catch {
            return .failure(error)
        }
    }

    private nonisolated static func updateActivity(
        id: String,
        state: SessionLiveActivityAttributes.ContentState
    ) async {
        let content = ActivityContent(state: state, staleDate: nil)
        for act in Activity<SessionLiveActivityAttributes>.activities where act.id == id {
            await act.update(content)
        }
    }

    private nonisolated static func endAllActivities() async {
        for remaining in Activity<SessionLiveActivityAttributes>.activities {
            await remaining.end(nil, dismissalPolicy: .immediate)
        }
    }
}
