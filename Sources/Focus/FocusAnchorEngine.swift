import CoreGraphics
import Foundation
import Observation

public enum FocusSignalSource: String, Sendable {
    case none = "未锁定"
    case tapAnchor = "点击锚点"
    case iBeamCursor = "I-Beam 文本光标"
    case typingDiff = "打字帧差分"
    case blinkingCaret = "闪烁光标吸附"
    case manualCursor = "手动聚焦光标"
}

@MainActor
@Observable
public final class FocusAnchorEngine {
    public private(set) var activeAnchor: CGPoint = CGPoint(x: 960, y: 600)
    public private(set) var signalSource: FocusSignalSource = .none
    public private(set) var pointerKind: DetectedPointerKind = .unknown
    public private(set) var lastRemotePointer: CGPoint = CGPoint(x: 960, y: 600)
    public private(set) var lastDiffRect: CGRect = .zero
    public private(set) var isFocusActive: Bool = false

    public var isCaretBlinkTrackingWindowActive: Bool {
        CFAbsoluteTimeGetCurrent() <= caretSearchDeadline
    }

    public var needsMetalFrameDiff: Bool {
        let now = CFAbsoluteTimeGetCurrent()
        return now <= typingTrackDeadline || now <= caretSearchDeadline
    }

    private var typingTrackDeadline: CFTimeInterval = 0
    private var caretSearchDeadline: CFTimeInterval = 0
    private var candidateBlinkRect: CGRect = .zero
    private var candidateBlinkTime: CFTimeInterval = 0
    private var candidateBlinkHits: Int = 0
    private weak var camera: ViewportCamera?

    public init(camera: ViewportCamera? = nil) {
        self.camera = camera
    }

    public func bind(camera: ViewportCamera) {
        self.camera = camera
    }

    public func setLaptopFoldedFocus(_ folded: Bool) {
        isFocusActive = folded
        guard let camera else { return }
        if folded {
            camera.focusOn(remotePoint: activeAnchor, desiredScale: camera.focusZoomScale, force: true)
            DiagnosticLog.shared.log(.focus, category: "Focus", "进入半折聚焦态 -> anchor=(\(Int(activeAnchor.x)),\(Int(activeAnchor.y))) scale=\(String(format: "%.1f", camera.focusZoomScale))")
        } else {
            camera.resetOverview()
            DiagnosticLog.shared.log(.focus, category: "Focus", "退出半折态 -> 恢复全屏概览")
        }
    }

    public func recordTapAnchor(_ remotePoint: CGPoint) {
        activeAnchor = remotePoint
        lastRemotePointer = remotePoint
        signalSource = .tapAnchor
        if isFocusActive {
            camera?.focusOn(remotePoint: remotePoint, force: false)
        }
    }

    public func recordPointerMove(_ remotePoint: CGPoint) {
        lastRemotePointer = remotePoint
        if pointerKind == .textIBeam {
            activeAnchor = remotePoint
            signalSource = .iBeamCursor
        }
    }

    public func recordPointerShape(_ packet: GraphicalPointerPacket) {
        let kind = PointerShapeAnalyzer.classify(packet)
        pointerKind = kind
        if kind == .textIBeam {
            activeAnchor = lastRemotePointer
            signalSource = .iBeamCursor
            DiagnosticLog.shared.log(.focus, category: "Focus", "检测到 I-Beam 文本光标 at (\(Int(lastRemotePointer.x)),\(Int(lastRemotePointer.y)))")
            if isFocusActive {
                camera?.focusOn(remotePoint: activeAnchor, force: false)
            }
        }
    }

    public func recordKeystroke(isFocusJump: Bool) {
        let now = CFAbsoluteTimeGetCurrent()
        // Resume auto-follow when user actively types on lower keyboard
        camera?.resumeAutoFocus()

        if isFocusJump {
            caretSearchDeadline = now + 1.4
            candidateBlinkHits = 0
            candidateBlinkRect = .zero
            DiagnosticLog.shared.log(.focus, category: "Focus", "触发焦点跳转键，启动 1.4s 闪烁光标搜索窗口")
        } else {
            typingTrackDeadline = now + 0.45
        }
    }

    /// Combines FreeRDP dirtyRect and Metal GPU pixel-diff rect to follow typing & detect blinking carets.
    public func processFrameUpdate(dirtyRect: CGRect, metalDiffRect: CGRect?, timestamp: CFTimeInterval) {
        let effectiveRect: CGRect
        if let mRect = metalDiffRect, mRect.width > 0, mRect.height > 0 {
            effectiveRect = mRect
        } else if dirtyRect.width > 0, dirtyRect.height > 0 {
            effectiveRect = dirtyRect
        } else {
            return
        }

        lastDiffRect = effectiveRect

        // Ignore full-screen redraws (window switches / video playback)
        if let desktop = camera?.desktopSize,
           effectiveRect.width > desktop.width * 0.65 && effectiveRect.height > desktop.height * 0.55 {
            return
        }

        // Mode A: Blinking caret search after Tab / Ctrl+L / Win
        if timestamp <= caretSearchDeadline {
            let isCaretShaped = effectiveRect.width >= 1 && effectiveRect.width <= 18
                && effectiveRect.height >= 10 && effectiveRect.height <= 64
            if isCaretShaped {
                let dist = hypot(effectiveRect.midX - candidateBlinkRect.midX, effectiveRect.midY - candidateBlinkRect.midY)
                let dt = timestamp - candidateBlinkTime
                if candidateBlinkHits > 0 && dist < 12 && dt >= 0.20 && dt <= 0.90 {
                    candidateBlinkHits += 1
                    candidateBlinkTime = timestamp
                    let point = CGPoint(x: effectiveRect.midX, y: effectiveRect.midY)
                    activeAnchor = point
                    signalSource = .blinkingCaret
                    DiagnosticLog.shared.log(.focus, category: "Focus", "闪烁光标吸附成功 at (\(Int(point.x)),\(Int(point.y)))")
                    if isFocusActive {
                        camera?.focusOn(remotePoint: point, force: false)
                    }
                    caretSearchDeadline = 0
                    return
                } else {
                    candidateBlinkRect = effectiveRect
                    candidateBlinkTime = timestamp
                    candidateBlinkHits = 1
                }
            } else if effectiveRect.width <= 600 && effectiveRect.height <= 90 {
                // Single-line input focus border highlight (e.g. browser address bar)
                let point = CGPoint(x: effectiveRect.minX + min(effectiveRect.width * 0.35, 160), y: effectiveRect.midY)
                activeAnchor = point
                signalSource = .typingDiff
                if isFocusActive {
                    camera?.focusOn(remotePoint: point, force: false)
                }
            }
        }

        // Mode B: Active typing trailing-edge tracking
        if timestamp <= typingTrackDeadline {
            guard effectiveRect.width <= 420 && effectiveRect.height <= 120 else { return }
            let trailingEdge = CGPoint(x: effectiveRect.maxX, y: effectiveRect.midY)
            let distanceFromAnchor = hypot(trailingEdge.x - activeAnchor.x, trailingEdge.y - activeAnchor.y)
            // Follow continuous typing or line wrap near the current input region
            if distanceFromAnchor < 480 || signalSource == .none {
                activeAnchor = trailingEdge
                signalSource = .typingDiff
                if isFocusActive {
                    camera?.focusOn(remotePoint: trailingEdge, force: false)
                }
            }
        }
    }

    public func focusOnCurrentCursor() {
        activeAnchor = lastRemotePointer
        signalSource = .manualCursor
        isFocusActive = true
        camera?.focusOn(remotePoint: lastRemotePointer, desiredScale: camera?.focusZoomScale ?? 2.1, force: true)
    }

    public func toggleOverviewZoom() {
        guard let camera else { return }
        if camera.targetScale > 1.15 {
            camera.resetOverview()
        } else {
            camera.focusOn(remotePoint: activeAnchor, desiredScale: camera.focusZoomScale, force: true)
        }
    }
}
