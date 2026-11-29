import ActivityKit
import Foundation
import UIKit

/// Manages the App Store-compliant Dynamic Island / Lock Screen Live Activity and standard
/// 30-second iOS background grace task for an active remote desktop session.
@MainActor
public final class SessionLiveActivityManager {
    private var activity: Activity<SessionLiveActivityAttributes>?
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

        // Clean up any stale activities from previous crashed/terminated sessions
        for existing in Activity<SessionLiveActivityAttributes>.activities {
            Task {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
        }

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
        let content = ActivityContent(state: state, staleDate: nil)

        do {
            activity = try Activity.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            DiagnosticLog.shared.log(.warn, category: "LiveActivity", "灵动岛启动失败: \(error.localizedDescription)")
        }
    }

    public func update(isConnected: Bool, statusText: String, transportLabel: String) {
        guard let activity else { return }
        let state = SessionLiveActivityAttributes.ContentState(
            isConnected: isConnected,
            statusText: statusText,
            transportLabel: transportLabel
        )
        let content = ActivityContent(state: state, staleDate: nil)
        Task {
            await activity.update(content)
        }
    }

    public func end() {
        endBackgroundGracePeriod()
        let current = activity
        activity = nil
        if let current {
            Task {
                await current.end(nil, dismissalPolicy: .immediate)
            }
        }
        for remaining in Activity<SessionLiveActivityAttributes>.activities {
            Task {
                await remaining.end(nil, dismissalPolicy: .immediate)
            }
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
}
