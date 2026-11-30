import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DuoRDPWidgetBundle: WidgetBundle {
    var body: some Widget {
        SessionLiveActivityWidget()
    }
}

struct SessionLiveActivityWidget: Widget {
    private let resumeURL = URL(string: "decktop://resume")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionLiveActivityAttributes.self) { context in
            let isStale = context.isStale
            let connected = context.state.isConnected && !isStale
            let tint = statusColor(isConnected: connected, isStale: isStale)

            // Lock Screen / Notification Center Banner
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(context.attributes.hostName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(context.attributes.protocolTag)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Text(bannerSubtitle(for: context))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(isStale ? 0.56 : 0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text(isStale ? "重连" : "返回")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(isStale ? Color.white.opacity(0.18) : Color.accentColor, in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.11))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(resumeURL)
        } dynamicIsland: { context in
            let isStale = context.isStale
            let connected = context.state.isConnected && !isStale
            let tint = statusColor(isConnected: connected, isStale: isStale)

            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint)
                        Text(context.attributes.protocolTag)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(tint)
                            .frame(width: 7, height: 7)
                        Text(statusBadgeText(isConnected: connected, isStale: isStale))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(isStale ? 0.65 : 0.9))
                    }
                    .padding(.trailing, 4)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.attributes.hostName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(context.attributes.address)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(isStale ? "轻点重新连接" : "轻点回到远程桌面")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(isStale ? Color.white.opacity(0.18) : Color.accentColor, in: Capsule())
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tint)
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                }
            } compactTrailing: {
                Text(context.attributes.protocolTag)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(isStale ? 0.56 : 0.92))
            } minimal: {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .widgetURL(resumeURL)
            .keylineTint(tint)
        }
    }

    private func statusColor(isConnected: Bool, isStale: Bool) -> Color {
        if isStale { return .gray }
        return isConnected ? .green : .orange
    }

    private func statusBadgeText(isConnected: Bool, isStale: Bool) -> String {
        if isStale { return "已断开" }
        return isConnected ? "已连接" : "重连中"
    }

    private func bannerSubtitle(for context: ActivityViewContext<SessionLiveActivityAttributes>) -> String {
        if context.isStale {
            return "\(context.attributes.address) · 会话已结束"
        }
        return "\(context.attributes.address) · \(context.state.statusText)"
    }
}
