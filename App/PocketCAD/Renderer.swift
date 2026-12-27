import CoreGraphics
import Metal
import PocketCADCore
import simd

/// Draws one solid with its edges, the ground grid and the axes. All geometry comes from `RenderBuffers`.
@MainActor
final class Renderer {
    static let colorFormat = MTLPixelFormat.bgra8Unorm
    static let depthFormat = MTLPixelFormat.depth32Float
    static let sampleCount = 4
    static let background = MTLClearColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1)

    struct Failure: Error {
        let message: String
    }

    // Must match Shaders.metal.
    private struct Uniforms {
        var clip: simd_float4x4
        var right: SIMD4<Float>
        var up: SIMD4<Float>
        var viewer: SIMD4<Float>
        var viewport: SIMD2<Float>
        var lineWidth: Float
    }

    private struct Model {
        let vertices: MTLBuffer
        let indices: MTLBuffer
        let indexCount: Int
        /// Nil when the solid has no edges, as with a sphere.
        let edges: MTLBuffer?
        let edgeCount: Int
        let grid: MTLBuffer
        let gridCount: Int
        let origin: Vec3
        let reach: Double
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let surface: MTLRenderPipelineState
    private let edge: MTLRenderPipelineState
    private let grid: MTLRenderPipelineState
    private let depth: MTLDepthStencilState
    private var model: Model?

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary()
        else { throw Failure(message: "This device cannot show 3D graphics.") }
        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: vertex)
            d.fragmentFunction = library.makeFunction(name: fragment)
            d.colorAttachments[0].pixelFormat = Renderer.colorFormat
            d.depthAttachmentPixelFormat = Renderer.depthFormat
            d.rasterSampleCount = Renderer.sampleCount
            return try device.makeRenderPipelineState(descriptor: d)
        }
        surface = try pipeline("surface_vertex", "surface_fragment")
        edge = try pipeline("edge_vertex", "line_fragment")
        grid = try pipeline("grid_vertex", "line_fragment")
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: d) else {
            throw Failure(message: "This device cannot show 3D graphics.")
        }
        self.depth = depth
        self.device = device
        self.queue = queue
    }

    func load(_ buffers: RenderBuffers?) throws {
        model = nil
        guard let buffers else { return }
        func upload<T>(_ values: [T]) -> MTLBuffer? {
            values.isEmpty ? nil : device.makeBuffer(bytes: values, length: values.count * MemoryLayout<T>.stride)
        }
        let edges = upload(buffers.edges)
        guard let vertices = upload(buffers.vertices), let indices = upload(buffers.indices),
            let grid = upload(buffers.grid), edges != nil || buffers.edges.isEmpty
        else { throw Failure(message: "There is not enough graphics memory for this model.") }
        model = Model(
            vertices: vertices, indices: indices, indexCount: buffers.indices.count,
            edges: edges, edgeCount: buffers.edges.count / 6,
            grid: grid, gridCount: buffers.grid.count / 12,
            origin: buffers.origin, reach: buffers.reach)
    }

    /// Draws one frame. `size` is in pixels and `scale` is pixels per point.
    func draw(
        camera: OrbitCamera, dimmed: Bool, size: Vec2, scale: Float, to pass: MTLRenderPassDescriptor,
        then finish: (MTLCommandBuffer) -> Void
    ) {
        guard let commands = queue.makeCommandBuffer(),
            let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        if let model, size.x > 0, size.y > 0 {
            encode(model, camera: camera, dimmed: dimmed, size: size, scale: scale, to: encoder)
        }
        encoder.endEncoding()
        finish(commands)
        commands.commit()
    }

    /// The same frame as an image. What is on screen itself cannot be read back.
    func image(camera: OrbitCamera, dimmed: Bool, size: Vec2, scale: Float) -> CGImage? {
        let width = Int(size.x)
        let height = Int(size.y)
        func texture(_ format: MTLPixelFormat, samples: Int) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            d.usage = .renderTarget
            d.sampleCount = samples
            d.textureType = samples > 1 ? .type2DMultisample : .type2D
            d.storageMode = samples > 1 ? .private : .shared
            return device.makeTexture(descriptor: d)
        }
        guard width > 0, height > 0, let target = texture(Renderer.colorFormat, samples: 1),
            let color = texture(Renderer.colorFormat, samples: Renderer.sampleCount),
            let depth = texture(Renderer.depthFormat, samples: Renderer.sampleCount),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            let pixels = context.data
        else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].resolveTexture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.colorAttachments[0].clearColor = Renderer.background
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1

        var commands: MTLCommandBuffer?
        draw(camera: camera, dimmed: dimmed, size: size, scale: scale, to: pass) { commands = $0 }
        commands?.waitUntilCompleted()
        guard commands?.status == .completed else { return nil }
        target.getBytes(
            pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }

    private func encode(
        _ model: Model, camera: OrbitCamera, dimmed: Bool, size: Vec2, scale: Float,
        to encoder: MTLRenderCommandEncoder
    ) {
        let depthRange = model.reach + (camera.target - model.origin).length
        let m = camera.clipMatrix(origin: model.origin, depth: depthRange, viewSize: size)
        let color = dimmed ? SIMD3<Float>(0.45, 0.45, 0.47) : SIMD3<Float>(0.95, 0.66, 0.25)
        var uniforms = Uniforms(
            clip: simd_float4x4(m[0], m[1], m[2], m[3]),
            right: SIMD4(SIMD3<Float>(camera.right), color.x),
            up: SIMD4(SIMD3<Float>(camera.up), color.y),
            viewer: SIMD4(SIMD3<Float>(camera.toViewer), color.z),
            viewport: SIMD2<Float>(size), lineWidth: scale)
        func setUniforms() {
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        }
        func drawLines(_ pipeline: MTLRenderPipelineState, _ buffer: MTLBuffer, _ count: Int) {
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.setDepthStencilState(depth)

        setUniforms()
        encoder.setRenderPipelineState(surface)
        encoder.setVertexBuffer(model.vertices, offset: 0, index: 0)
        // Pushed back a little, so that lines on a face are not hidden by it.
        encoder.setDepthBias(4, slopeScale: 2 * scale, clamp: 0)
        encoder.drawIndexedPrimitives(
            type: .triangle, indexCount: model.indexCount, indexType: .uint32, indexBuffer: model.indices,
            indexBufferOffset: 0)
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)

        drawLines(grid, model.grid, model.gridCount)
        if let edges = model.edges {
            uniforms.lineWidth = 1.5 * scale
            setUniforms()
            drawLines(edge, edges, model.edgeCount)
        }
    }
}
