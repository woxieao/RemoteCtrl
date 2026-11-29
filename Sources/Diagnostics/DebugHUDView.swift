import SwiftUI
import UIKit

public struct DebugHUDView: View {
    public let protocolKind: RemoteProtocolKind
    @Bindable public var camera: ViewportCamera
    public let focusEngine: FocusAnchorEngine
    public let posture: DevicePostureCoordinator
    public let fps: Double
    public let transportSummary: String
    @Binding public var showVisualOverlay: Bool

    @State private var logStore = DiagnosticLog.shared
    @State private var hostInput: String = DiagnosticLog.shared.lanLogHost

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("RemoteCtrl 诊断台 [\(protocolKind.shortTag)]")
                    .font(.headline)
                Spacer()
                Text(String(format: "%.0f FPS · %@", fps, transportSummary))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    statBadge("形态", posture.layoutProfile.formFactor.rawValue)
                    statBadge("尺寸", "\(Int(posture.layoutProfile.containerSize.width))x\(Int(posture.layoutProfile.containerSize.height))")
                    statBadge("铰链", posture.hingeAngleDegrees.map { String(format: "%.1f°", $0) } ?? "直板机")
                    statBadge("聚焦源", focusEngine.signalSource.rawValue)
                    statBadge("光标", focusEngine.pointerKind.rawValue)
                }
            }

            if protocolKind.category == .graphicalDesktop {
                Toggle("可视化叠加（折痕/差分框/死区）", isOn: $showVisualOverlay)
                    .font(.caption)

                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "聚焦放大倍率: %.2fx", camera.focusZoomScale))
                        .font(.caption.monospaced())
                    Slider(value: $camera.focusZoomScale, in: 1.2...3.5, step: 0.1)

                    Text(String(format: "打字防抖死区: %.0f%%", camera.deadzoneRatio * 100))
                        .font(.caption.monospaced())
                    Slider(value: $camera.deadzoneRatio, in: 0.2...0.8, step: 0.05)
                }
            }

            Toggle("强制上下分屏控制台", isOn: Binding(
                get: { posture.manualLaptopModeOverride },
                set: { posture.setManualLaptopOverride($0) }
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

public struct DebugVisualOverlayCanvas: View {
    public let camera: ViewportCamera
    public let focusEngine: FocusAnchorEngine
    public let posture: DevicePostureCoordinator

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                let dzW = size.width * camera.deadzoneRatio
                let dzH = size.height * camera.deadzoneRatio
                Rectangle()
                    .stroke(Color.cyan.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .frame(width: dzW, height: dzH)
                    .position(x: size.width * 0.5, y: size.height * 0.5)

                let anchorPt = camera.remotePointToView(focusEngine.activeAnchor, in: size)
                Circle()
                    .stroke(Color.mint, lineWidth: 2)
                    .frame(width: 22, height: 22)
                    .position(anchorPt)

                if focusEngine.lastDiffRect.width > 0 && focusEngine.lastDiffRect.height > 0 {
                    let tl = camera.remotePointToView(focusEngine.lastDiffRect.origin, in: size)
                    let br = camera.remotePointToView(
                        CGPoint(x: focusEngine.lastDiffRect.maxX, y: focusEngine.lastDiffRect.maxY),
                        in: size
                    )
                    Rectangle()
                        .stroke(Color.orange.opacity(0.85), lineWidth: 1.5)
                        .frame(width: max(4, br.x - tl.x), height: max(4, br.y - tl.y))
                        .position(x: (tl.x + br.x) * 0.5, y: (tl.y + br.y) * 0.5)
                }

                ForEach(Array(posture.divisionRegions.enumerated()), id: \.offset) { _, rect in
                    Rectangle()
                        .fill(Color.yellow.opacity(0.22))
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
            .allowsHitTesting(false)
        }
    }
}
