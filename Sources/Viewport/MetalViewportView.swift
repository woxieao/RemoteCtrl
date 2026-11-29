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

public struct MetalViewportView: UIViewRepresentable {
    public let camera: ViewportCamera
    public let focusEngine: FocusAnchorEngine
    public let frameBridge: MetalFrameCoordinator
    public let enableNativeMultiTouch: Bool
    public let onTapRemote: @MainActor (CGPoint) -> Void
    public let onTouchEvent: @MainActor (TouchPhaseEvent) -> Void

    public enum TouchPhaseEvent: Sendable {
        case began(id: Int32, point: CGPoint)
        case moved(id: Int32, point: CGPoint)
        case ended(id: Int32, point: CGPoint)
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(
            camera: camera,
            focusEngine: focusEngine,
            frameBridge: frameBridge,
            enableNativeMultiTouch: enableNativeMultiTouch,
            onTapRemote: onTapRemote,
            onTouchEvent: onTouchEvent
        )
    }

    public func makeUIView(context: Context) -> InteractiveMTKView {
        let view = InteractiveMTKView(frame: .zero, device: frameBridge.device)
        view.clearColor = MTLClearColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1.0)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 120
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.isMultipleTouchEnabled = true
        view.delegate = context.coordinator
        view.coordinator = context.coordinator

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.numberOfTapsRequired = 1
        view.addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTwoFingerPan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        view.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(pinch)

        return view
    }

    public func updateUIView(_ uiView: InteractiveMTKView, context: Context) {
        context.coordinator.enableNativeMultiTouch = enableNativeMultiTouch
    }

    @MainActor
    public final class Coordinator: NSObject, MTKViewDelegate {
        let camera: ViewportCamera
        let focusEngine: FocusAnchorEngine
        let frameBridge: MetalFrameCoordinator
        var enableNativeMultiTouch: Bool
        let onTapRemote: @MainActor (CGPoint) -> Void
        let onTouchEvent: @MainActor (TouchPhaseEvent) -> Void

        private var lastDrawTime: CFTimeInterval = CACurrentMediaTime()
        private var lastPanLocation: CGPoint = .zero
        private var activeTouchIDs: [ObjectIdentifier: Int32] = [:]
        private var nextTouchID: Int32 = 1

        init(
            camera: ViewportCamera,
            focusEngine: FocusAnchorEngine,
            frameBridge: MetalFrameCoordinator,
            enableNativeMultiTouch: Bool,
            onTapRemote: @escaping @MainActor (CGPoint) -> Void,
            onTouchEvent: @escaping @MainActor (TouchPhaseEvent) -> Void
        ) {
            self.camera = camera
            self.focusEngine = focusEngine
            self.frameBridge = frameBridge
            self.enableNativeMultiTouch = enableNativeMultiTouch
            self.onTapRemote = onTapRemote
            self.onTouchEvent = onTouchEvent
        }

        public nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        public nonisolated func draw(in view: MTKView) {
            MainActor.assumeIsolated {
                let now = CACurrentMediaTime()
                let dt = now - lastDrawTime
                lastDrawTime = now

                camera.step(dt: dt)
                frameBridge.render(in: view, camera: camera, pointerPosition: focusEngine.lastRemotePointer)
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let loc = gesture.location(in: view)
            let remote = camera.viewPointToRemote(loc, in: view.bounds.size)
            focusEngine.recordTapAnchor(remote)
            onTapRemote(remote)
        }

        @objc func handleTwoFingerPan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 1, view.bounds.height > 1 else { return }
            let loc = gesture.location(in: view)
            if gesture.state == .began {
                lastPanLocation = loc
                return
            }
            let dx = (loc.x - lastPanLocation.x) / view.bounds.width
            let dy = (loc.y - lastPanLocation.y) / view.bounds.height
            lastPanLocation = loc
            camera.applyManualPan(deltaNormalized: CGPoint(x: dx, y: dy))
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view, view.bounds.width > 1, view.bounds.height > 1 else { return }
            if gesture.state == .changed {
                let loc = gesture.location(in: view)
                let anchor = CGPoint(x: loc.x / view.bounds.width, y: loc.y / view.bounds.height)
                camera.applyManualZoom(scaleMultiplier: gesture.scale, anchorNormalized: anchor)
                gesture.scale = 1.0
            }
        }

        func forwardTouches(_ touches: Set<UITouch>, phase: UITouch.Phase, in view: UIView) {
            guard enableNativeMultiTouch else { return }
            for touch in touches {
                let key = ObjectIdentifier(touch)
                let remote = camera.viewPointToRemote(touch.location(in: view), in: view.bounds.size)
                switch phase {
                case .began:
                    let tid = nextTouchID
                    nextTouchID = nextTouchID >= 1000 ? 1 : nextTouchID + 1
                    activeTouchIDs[key] = tid
                    onTouchEvent(.began(id: tid, point: remote))
                case .moved:
                    if let tid = activeTouchIDs[key] {
                        onTouchEvent(.moved(id: tid, point: remote))
                    }
                case .ended, .cancelled:
                    if let tid = activeTouchIDs.removeValue(forKey: key) {
                        onTouchEvent(.ended(id: tid, point: remote))
                    }
                default:
                    break
                }
            }
        }
    }
}

public final class InteractiveMTKView: MTKView {
    weak var coordinator: MetalViewportView.Coordinator?

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        coordinator?.forwardTouches(touches, phase: .began, in: self)
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesMoved(touches, with: event)
        coordinator?.forwardTouches(touches, phase: .moved, in: self)
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        coordinator?.forwardTouches(touches, phase: .ended, in: self)
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        coordinator?.forwardTouches(touches, phase: .cancelled, in: self)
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
    private var cursorSize: CGSize = .zero
    private var cursorHotspot: CGPoint = .zero
    private var hasCursor: Bool = false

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
        }
    }

    public func uploadFrame(_ packet: GraphicalFramePacket, computeDiff: Bool) -> CGRect? {
        guard let device, packet.width > 0, packet.height > 0 else { return nil }

        ensureTextures(width: packet.width, height: packet.height, device: device)
        guard let currTex = desktopTexture, let prevTex = previousDesktopTexture else { return nil }

        // Copy current texture into previous before overwriting if diff is requested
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
}
