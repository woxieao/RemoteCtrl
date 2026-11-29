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
    private let resumeURL = URL(string: "duordp://resume")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionLiveActivityAttributes.self) { context in
            // Lock Screen / Notification Center Banner
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(statusColor(context.state.isConnected).opacity(0.18))
                        .frame(width: 40, height: 40)
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(statusColor(context.state.isConnected))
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
                    Text("\(context.attributes.address) · \(context.state.statusText)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text("返回")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.accentColor, in: Capsule())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.11))
            .activitySystemActionForegroundColor(.white)
            .widgetURL(resumeURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "desktopcomputer")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(statusColor(context.state.isConnected))
                        Text(context.attributes.protocolTag)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, 4)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(statusColor(context.state.isConnected))
                            .frame(width: 7, height: 7)
                        Text(context.state.isConnected ? "已连接" : "重连中")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.9))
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
                        Text("轻点回到远程桌面")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.accentColor, in: Capsule())
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(statusColor(context.state.isConnected))
                    Circle()
                        .fill(statusColor(context.state.isConnected))
                        .frame(width: 5, height: 5)
                }
            } compactTrailing: {
                Text(context.attributes.protocolTag)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white.opacity(0.92))
            } minimal: {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(statusColor(context.state.isConnected))
            }
            .widgetURL(resumeURL)
            .keylineTint(statusColor(context.state.isConnected))
        }
    }

    private func statusColor(_ isConnected: Bool) -> Color {
        isConnected ? .green : .orange
    }
}
