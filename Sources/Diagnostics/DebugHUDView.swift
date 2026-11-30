import SwiftUI
import UIKit

public struct DebugHUDView: View {
    public let protocolKind: RemoteProtocolKind
    public let desktopSize: CGSize
    public let layoutProfile: AdaptiveLayoutProfile
    public let hingeAngleDegrees: Double?
    public let isConsoleDrawerExpanded: Bool
    public let fps: Double
    public let transportSummary: String
    public let onSetConsoleDrawerExpanded: (Bool) -> Void

    @State private var logStore = DiagnosticLog.shared
    @State private var hostInput: String = DiagnosticLog.shared.lanLogHost

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Decktop 诊断台 [\(protocolKind.shortTag)]")
                    .font(.headline)
                Spacer()
                Text(String(format: "%.0f FPS · %@", fps, transportSummary))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    statBadge("形态", layoutProfile.formFactor.rawValue)
                    statBadge("容器", "\(Int(layoutProfile.containerSize.width))x\(Int(layoutProfile.containerSize.height))")
                    statBadge("桌面", "\(Int(desktopSize.width))x\(Int(desktopSize.height))")
                    statBadge("铰链", hingeAngleDegrees.map { String(format: "%.1f°", $0) } ?? "直板机")
                }
            }

            Toggle("展开底部键鼠面板", isOn: Binding(
                get: { isConsoleDrawerExpanded },
                set: { onSetConsoleDrawerExpanded($0) }
            ))
            .font(.caption)

            HStack(spacing: 8) {
                TextField("Windows 日志接收 IP (UDP 19876)", text: $hostInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .keyboardType(.decimalPad)
                Button("应用") {
                    logStore.lanLogHost = hostInput
                    logStore.log(.info, category: "Diag", "LAN 日志推流已指向 \(hostInput):\(logStore.lanLogPort)")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("复制日志") {
                    UIPasteboard.general.string = logStore.exportText
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(logStore.entries.suffix(40)) { entry in
                        Text(entry.formattedLine)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(color(for: entry.level))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(height: 110)
            .padding(6)
            .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(radius: 12)
    }

    private func statBadge(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption.bold())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
    }

    private func color(for level: LogLevel) -> Color {
        switch level {
        case .error: .red
        case .warn: .yellow
        case .focus: .mint
        case .info: .white
        case .debug: .gray
        }
    }
}
