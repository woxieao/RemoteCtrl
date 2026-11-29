import CoreGraphics
import Foundation

public enum DetectedPointerKind: String, Sendable {
    case unknown
    case arrow
    case textIBeam
    case hand
    case hidden
}

public enum PointerShapeAnalyzer {
    /// Heuristic classifier for Windows RGBA32 cursor bitmaps to recognize I-Beam text cursors.
    public static func classify(_ packet: GraphicalPointerPacket) -> DetectedPointerKind {
        if packet.isNull { return .hidden }
        if packet.isDefault { return .arrow }
        guard let data = packet.rgbaData, packet.width > 4, packet.height > 4 else {
            return .unknown
        }

        let w = packet.width
        let h = packet.height
        let expected = w * h * 4
        guard data.count >= expected else { return .unknown }

        var minX = w
        var maxX = 0
        var minY = h
        var maxY = 0
        var opaqueCount = 0
        var centerColumnCount = 0
        let hotX = Int(packet.hotspot.x)
        let hotY = Int(packet.hotspot.y)

        data.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for y in 0..<h {
                for x in 0..<w {
                    let alpha = ptr[(y * w + x) * 4 + 3]
                    if alpha > 32 {
                        opaqueCount += 1
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                        if abs(x - hotX) <= 2 {
                            centerColumnCount += 1
                        }
                    }
                }
            }
        }

        guard opaqueCount > 8, maxX >= minX, maxY >= minY else { return .unknown }
        let boxW = max(1, maxX - minX + 1)
        let boxH = max(1, maxY - minY + 1)
        let aspect = Double(boxH) / Double(boxW)

        // Windows I-Beam: tall narrow bounding box, hotspot near middle, strong vertical stem along hotspot X.
        let hotInsideVerticalMid = hotY >= minY + boxH / 4 && hotY <= maxY - boxH / 4
        let stemRatio = Double(centerColumnCount) / Double(opaqueCount)
        if aspect >= 1.5 && boxW <= 16 && boxH >= 12 && hotInsideVerticalMid && stemRatio >= 0.45 {
            return .textIBeam
        }

        if hotX <= minX + 2 && hotY <= minY + 2 {
            return .arrow
        }

        return .unknown
    }
}
