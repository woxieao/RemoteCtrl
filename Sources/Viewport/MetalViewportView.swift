import Metal
import MetalKit
import SwiftUI
import UIKit

private struct ViewportUniforms {
    var uvRect: SIMD4<Float>
    var cursorRect: SIMD4<Float>
    var hasCursor: UInt32
    var padding0: UInt32 = 0
    var padding1: UInt32 = 0
    var padding2: UInt32 = 0
}

private struct MetalDiffBounds {
    var minX: UInt32
    var minY: UInt32
    var maxX: UInt32
    var maxY: UInt32
    var changedCount: UInt32
}

/// Thin Metal viewport bridge that renders remote frames at up to 120Hz (100% Aspect-Fit at scale 1.0)
/// and delegates all pointer gestures to the shared `PointerController`.
public struct MetalViewportView: UIViewRepresentable {
    public let camera: ViewportCamera
    public let pointer: PointerController
    public let frameBridge: MetalFrameCoordinator

    public func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera, pointer: pointer, frameBridge: frameBridge)
    }

    public func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: frameBridge.device)
        view.clearColor = MTLClearColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1.0)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.isMultipleTouchEnabled = true
        view.delegate = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        tap.numberOfTouchesRequired = 1
        view.addGestureRecognizer(tap)

        let twoFingerTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerTap(_:)))
        twoFingerTap.numberOfTapsRequired = 1
        twoFingerTap.numberOfTouchesRequired = 2
        view.addGestureRecognizer(twoFingerTap)

        let singlePan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSinglePan(_:)))
        singlePan.minimumNumberOfTouches = 1
        singlePan.maximumNumberOfTouches = 1
        singlePan.delegate = context.coordinator
        view.addGestureRecognizer(singlePan)

        // MacBook-style double-tap-and-hold drag
        let tapHoldDrag = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTapHoldDrag(_:)))
        tapHoldDrag.numberOfTapsRequired = 1
        tapHoldDrag.minimumPressDuration = 0.08
        tapHoldDrag.allowableMovement = 32
        tapHoldDrag.delegate = context.coordinator
        view.addGestureRecognizer(tapHoldDrag)

        let twoFingerPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        twoFingerPan.minimumNumberOfTouches = 2
        twoFingerPan.maximumNumberOfTouches = 2
        twoFingerPan.delegate = context.coordinator
        view.addGestureRecognizer(twoFingerPan)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)

        return view
    }

    public func updateUIView(_ uiView: MTKView, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        let camera: ViewportCamera
        let pointer: PointerController
        let frameBridge: MetalFrameCoordinator

        private var lastDrawTime: CFTimeInterval = CACurrentMediaTime()
        private var lastTwoFingerLoc: CGPoint = .zero
        private var lastTapHoldLoc: CGPoint = .zero

        init(camera: ViewportCamera, pointer: PointerController, frameBridge: MetalFrameCoordinator) {
            self.camera = camera
            self.pointer = pointer
            self.frameBridge = frameBridge
        }

        public nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        public nonisolated func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                let dt = now - lastDrawTime
                lastDrawTime = now

                camera.step(dt: dt)
                frameBridge.render(in: view, camera: camera, pointerPosition: pointer.remotePosition)
            }
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // Allow pinch and two-finger pan together when manually zooming/panning
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer)
                || (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let remote = camera.viewPointToRemote(gesture.location(in: view), in: view.bounds.size)
            pointer.handleViewportTap(at: remote)
        }

        @objc func handleTwoFingerTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let remote = camera.viewPointToRemote(gesture.location(in: view), in: view.bounds.size)
            pointer.handleViewportTwoFingerTap(at: remote)
        }

        @objc func handleSinglePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            let remote = camera.viewPointToRemote(loc, in: view.bounds.size)
            switch gesture.state {
            case .began:
                pointer.handleViewportSinglePanBegan(at: remote)
            case .changed:
                let trans = gesture.translation(in: view)
                let vel = gesture.velocity(in: view)
                gesture.setTranslation(.zero, in: view)
                pointer.handleViewportSinglePanChanged(translation: trans, velocity: vel, absoluteRemote: remote)
            case .ended, .cancelled, .failed:
                pointer.handleViewportSinglePanEnded()
            default:
                break
            }
        }

        @objc func handleTapHoldDrag(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            switch gesture.state {
            case .began:
                lastTapHoldLoc = loc
                if pointer.mode == .directTouch {
                    pointer.moveCursorAbsolute(to: camera.viewPointToRemote(loc, in: view.bounds.size))
                }
                pointer.beginTapHoldDrag()
            case .changed:
                if pointer.mode == .directTouch {
                    pointer.moveCursorAbsolute(to: camera.viewPointToRemote(loc, in: view.bounds.size))
                } else {
                    let delta = CGPoint(x: loc.x - lastTapHoldLoc.x, y: loc.y - lastTapHoldLoc.y)
                    lastTapHoldLoc = loc
                    pointer.moveCursorByTrackpad(translation: delta, velocity: .zero, sensitivity: 1.25)
                }
            case .ended, .cancelled, .failed:
                pointer.endTapHoldDrag()
            default:
                break
            }
        }

        @objc func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 1, view.bounds.height > 1 else { return }
            let loc = gesture.location(in: view)
            if gesture.state == .began {
                lastTwoFingerLoc = loc
                return
            }
            if camera.scale > 1.05 {
                let dx = (loc.x - lastTwoFingerLoc.x) / view.bounds.width
                let dy = (loc.y - lastTwoFingerLoc.y) / view.bounds.height
                lastTwoFingerLoc = loc
                camera.applyManualPan(deltaNormalized: CGPoint(x: dx, y: dy))
            } else {
                let trans = gesture.translation(in: view)
                gesture.setTranslation(.zero, in: view)
                pointer.scroll(delta: trans)
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 1, view.bounds.height > 1 else { return }
            if gesture.state == .changed {
                let loc = gesture.location(in: view)
                let anchor = CGPoint(x: loc.x / view.bounds.width, y: loc.y / view.bounds.height)
                camera.applyManualZoom(scaleMultiplier: gesture.scale, anchorNormalized: anchor)
                gesture.scale = 1.0
            } else if gesture.state == .ended && camera.targetScale < 1.05 {
                camera.resetOverview()
            }
        }
    }
}

/// Manages Metal textures, 120Hz frame rendering, and 1/4 downsampled GPU frame-diff computation.
@MainActor
public final class MetalFrameCoordinator {
    public let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private var renderPipeline: MTLRenderPipelineState?
    private var diffPipeline: MTLComputePipelineState?
    private var diffBuffer: MTLBuffer?

    private var desktopTexture: MTLTexture?
    private var previousDesktopTexture: MTLTexture?
    private var cursorTexture: MTLTexture?
    private var defaultCursorTexture: MTLTexture?
    private var cursorSize: CGSize = CGSize(width: 24, height: 24)
    private var cursorHotspot: CGPoint = CGPoint(x: 2, y: 2)
    private var hasCursor: Bool = true

    public private(set) var renderedFPS: Double = 0
    private var frameCounter: Int = 0
    private var fpsWindowStart: CFTimeInterval = CACurrentMediaTime()

    public init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "viewportVertexShader")
            desc.fragmentFunction = library.makeFunction(name: "viewportFragmentShader")
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            self.renderPipeline = try? dev.makeRenderPipelineState(descriptor: desc)

            if let diffFn = library.makeFunction(name: "frameDiffKernel") {
                self.diffPipeline = try? dev.makeComputePipelineState(function: diffFn)
            }
            self.diffBuffer = dev.makeBuffer(length: MemoryLayout<MetalDiffBounds>.stride, options: .storageModeShared)
            self.defaultCursorTexture = Self.makeFallbackArrowTexture(device: dev)
            self.cursorTexture = self.defaultCursorTexture
            self.hasCursor = (self.defaultCursorTexture != nil)
        }
    }

    public func uploadFrame(_ packet: GraphicalFramePacket, computeDiff: Bool) -> CGRect? {
        guard let device, packet.width > 0, packet.height > 0 else { return nil }

        ensureTextures(width: packet.width, height: packet.height, device: device)
        guard let currTex = desktopTexture, let prevTex = previousDesktopTexture else { return nil }

        if computeDiff, let cmdBuf = commandQueue?.makeCommandBuffer(), let blit = cmdBuf.makeBlitCommandEncoder() {
            blit.copy(from: currTex, to: prevTex)
            blit.endEncoding()
            cmdBuf.commit()
            cmdBuf.waitUntilCompleted()
        }

        packet.bgraData.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            let region = MTLRegionMake2D(0, 0, packet.width, packet.height)
            currTex.replace(region: region, mipmapLevel: 0, withBytes: ptr, bytesPerRow: packet.stride)
        }

        frameCounter += 1
        let now = CACurrentMediaTime()
        if now - fpsWindowStart >= 1.0 {
            renderedFPS = Double(frameCounter) / (now - fpsWindowStart)
            frameCounter = 0
            fpsWindowStart = now
        }

        guard computeDiff else { return nil }
        return runDiffCompute(prev: prevTex, curr: currTex)
    }

    public func uploadPointer(_ packet: GraphicalPointerPacket) {
        if packet.isNull {
            hasCursor = false
            return
        }
        if packet.isDefault || packet.rgbaData == nil {
            if let fallback = defaultCursorTexture {
                cursorTexture = fallback
                cursorSize = CGSize(width: 24, height: 24)
                cursorHotspot = CGPoint(x: 2, y: 2)
                hasCursor = true
            }
            return
        }
        guard let device, let data = packet.rgbaData, packet.width > 0, packet.height > 0 else {
            return
        }

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: packet.width,
            height: packet.height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return }
        data.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            tex.replace(
                region: MTLRegionMake2D(0, 0, packet.width, packet.height),
                mipmapLevel: 0,
                withBytes: ptr,
                bytesPerRow: packet.width * 4
            )
        }
        cursorTexture = tex
        cursorSize = CGSize(width: packet.width, height: packet.height)
        cursorHotspot = packet.hotspot
        hasCursor = true
    }

    func render(in view: MTKView, camera: ViewportCamera, pointerPosition: CGPoint) {
        guard let pipeline = renderPipeline,
              let queue = commandQueue,
              let drawable = view.currentDrawable,
              let rpd = view.currentRenderPassDescriptor,
              let tex = desktopTexture else {
            return
        }

        let viewSize = view.bounds.size
        let uvRect = camera.visibleUVRect(forViewSize: viewSize)

        var cursorRectVec = SIMD4<Float>(0, 0, 0, 0)
        var showCursor: UInt32 = 0
        if hasCursor, cursorTexture != nil, viewSize.width > 1, viewSize.height > 1 {
            let screenPos = camera.remotePointToView(pointerPosition, in: viewSize)
            let drawW = cursorSize.width * min(camera.scale, 2.0) * 0.75
            let drawH = cursorSize.height * min(camera.scale, 2.0) * 0.75
            let originX = (screenPos.x - cursorHotspot.x * 0.75) / viewSize.width
            let originY = (screenPos.y - cursorHotspot.y * 0.75) / viewSize.height
            cursorRectVec = SIMD4<Float>(
                Float(originX),
                Float(originY),
                Float(drawW / viewSize.width),
                Float(drawH / viewSize.height)
            )
            showCursor = 1
        }

        var uniforms = ViewportUniforms(
            uvRect: SIMD4<Float>(
                Float(uvRect.origin.x),
                Float(uvRect.origin.y),
                Float(uvRect.width),
                Float(uvRect.height)
            ),
            cursorRect: cursorRectVec,
            hasCursor: showCursor
        )

        guard let cmd = queue.makeCommandBuffer(),
              let encoder = cmd.makeRenderCommandEncoder(descriptor: rpd) else {
            return
        }

        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<ViewportUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ViewportUniforms>.stride, index: 0)
        encoder.setFragmentTexture(tex, index: 0)
        encoder.setFragmentTexture(cursorTexture ?? tex, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()

        cmd.present(drawable)
        cmd.commit()
    }

    private func ensureTextures(width: Int, height: Int, device: MTLDevice) {
        if let existing = desktopTexture, existing.width == width, existing.height == height {
            return
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        desktopTexture = device.makeTexture(descriptor: desc)
        previousDesktopTexture = device.makeTexture(descriptor: desc)
    }

    private func runDiffCompute(prev: MTLTexture, curr: MTLTexture) -> CGRect? {
        guard let diffPipeline, let diffBuffer, let cmd = commandQueue?.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else {
            return nil
        }

        let ptr = diffBuffer.contents().bindMemory(to: MetalDiffBounds.self, capacity: 1)
        ptr.pointee = MetalDiffBounds(
            minX: UInt32.max,
            minY: UInt32.max,
            maxX: 0,
            maxY: 0,
            changedCount: 0
        )

        var strideVal: UInt32 = 4
        let gridW = (curr.width + 3) / 4
        let gridH = (curr.height + 3) / 4

        enc.setComputePipelineState(diffPipeline)
        enc.setTexture(prev, index: 0)
        enc.setTexture(curr, index: 1)
        enc.setBuffer(diffBuffer, offset: 0, index: 0)
        enc.setBytes(&strideVal, length: MemoryLayout<UInt32>.stride, index: 1)

        let tgSize = MTLSize(width: 16, height: 16, depth: 1)
        let tgCount = MTLSize(
            width: (gridW + tgSize.width - 1) / tgSize.width,
            height: (gridH + tgSize.height - 1) / tgSize.height,
            depth: 1
        )
        enc.dispatchThreadgroups(tgCount, threadsPerThreadgroup: tgSize)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let result = ptr.pointee
        guard result.changedCount > 0, result.maxX >= result.minX, result.maxY >= result.minY else {
            return nil
        }
        return CGRect(
            x: Int(result.minX),
            y: Int(result.minY),
            width: Int(result.maxX - result.minX + strideVal),
            height: Int(result.maxY - result.minY + strideVal)
        )
    }

    /// Generates a crisp 24x24 white arrow cursor with black outline so cursor is always visible on default/initial frames.
    private static func makeFallbackArrowTexture(device: MTLDevice) -> MTLTexture? {
        let size = 24
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Flip to top-left origin so arrow tip points to (2, 2)
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: 1, y: -1)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: 2, y: 2))
        path.addLine(to: CGPoint(x: 2, y: 20))
        path.addLine(to: CGPoint(x: 7, y: 15.5))
        path.addLine(to: CGPoint(x: 10.5, y: 22))
        path.addLine(to: CGPoint(x: 13.5, y: 20.5))
        path.addLine(to: CGPoint(x: 10, y: 14))
        path.addLine(to: CGPoint(x: 16.5, y: 14))
        path.closeSubpath()

        ctx.addPath(path)
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.setStrokeColor(UIColor.black.cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineJoin(.round)
        ctx.drawPath(using: .fillStroke)

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm,
            width: size,
            height: size,
            mipmapped: false
        )
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        rgba.withUnsafeBytes { raw in
            guard let ptr = raw.baseAddress else { return }
            tex.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: ptr, bytesPerRow: size * 4)
        }
        return tex
    }
}
