import AppKit
import MetalKit
import SwiftUI
import simd

/// The city volumes use the same geographic coordinates as the vector map. Z is height in
/// world units. Metal rasterizes the complete solid faces against a depth buffer.
final class DistrictRelief: @unchecked Sendable {
    static let umedaRoof = 173.0

    struct Vertex {
        var point: SIMD4<Float>
        var color: SIMD4<Float>
    }

    struct Chunk {
        let bounds: CGRect
        let buffer: MTLBuffer?
        let count: Int
    }

    let chunks: [Chunk]
    var canRender: Bool { DistrictMetal.shared != nil }

    init(city: DistrictGeography, place: JapanDistrict) {
        let device = DistrictMetal.shared?.device
        var meshes: [SIMD2<Int32>: Mesh] = [:]
        let tile = 210.0
        for building in city.buildings {
            let center = building.footprint[0]
            let key = SIMD2(Int32(floor(center.x / tile)), Int32(floor(center.y / tile)))
            let ground = city.terrain.elevation(center)
            meshes[key, default: Mesh()].building(building, ground: ground)
        }
        var out: [Chunk] = meshes.map { key, mesh in
            let area = CGRect(x: Double(key.x) * tile - 52, y: Double(key.y) * tile - 52,
                              width: tile + 104, height: tile + 104)
            return Self.chunk(mesh, area: area, device: device)
        }
        var landmark = Mesh()
        landmark.umeda(at: .zero)
        out.append(Self.chunk(landmark, area: CGRect(x: -88, y: -88, width: 176, height: 176), device: device))
        chunks = out
    }

    private static func chunk(_ mesh: Mesh, area: CGRect, device: MTLDevice?) -> Chunk {
        let buffer = mesh.vertices.withUnsafeBufferPointer { vertices -> MTLBuffer? in
            guard let start = vertices.baseAddress else { return nil }
            return device?.makeBuffer(bytes: start, length: vertices.count * MemoryLayout<Vertex>.stride,
                                      options: .storageModeShared)
        }
        return Chunk(bounds: area, buffer: buffer, count: mesh.vertices.count)
    }

    private struct Mesh {
        var vertices: [Vertex] = []
        private let windowColors: [UInt32] = [0x698CA0, 0x749AAD, 0x557D99, 0xADB18F, 0x566F81, 0xA49874]

        mutating func building(_ building: DistrictGeography.Building, ground: Double) {
            let foot = building.footprint
            let floor = foot.map { Self.point($0, ground + building.base) }
            let roof = foot.map { Self.point($0, ground + building.height) }
            let cap: UInt32 = [0x4C5563, 0x485565, 0x536474][building.kind]
            let wall: UInt32 = [0x384351, 0x3B4959, 0x435160][building.kind]
            for i in foot.indices {
                let j = (i + 1) % foot.count
                let edge = foot[j] - foot[i]
                let angle = atan2(edge.y, edge.x)
                let light = 0.83 + 0.16 * cos(angle - 0.4)
                quad(floor[i], floor[j], roof[j], roof[i], Self.color(wall, gain: light))
            }
            for i in stride(from: 0, to: building.roofTriangles.count, by: 3) {
                let ids = building.roofTriangles
                triangle(roof[ids[i]], roof[ids[i + 1]], roof[ids[i + 2]], Self.color(cap))
            }
        }

        mutating func umeda(at q: CGPoint) {
            let forecourt = CGRect(x: q.x - 57, y: q.y - 47, width: 114, height: 94)
            prism(forecourt, from: 0, to: 4, base: 0x4C5462, cap: 0x3A4D53, bevel: 8)
            for i in [-1.0, 1.0] {
                let tower = CGRect(x: q.x + i * 38 - 19, y: q.y - 22, width: 38, height: 51)
                prism(tower.insetBy(dx: -2, dy: -2), from: 4, to: 16, base: 0x58677B, cap: 0x71869A, bevel: 3)
                prism(tower, from: 16, to: 151, base: 0x526D88, cap: 0x8194A5, bevel: 3)
                windows(tower, z: 17, top: 151, stride: 3.6, shift: i < 0 ? 1 : 4, special: true)
                for x in [tower.minX + 6, tower.maxX - 8] {
                    prism(CGRect(x: x, y: tower.maxY - 0.3, width: 1.5, height: 1.5), from: 18, to: 151,
                          base: 0x8399AD, cap: 0xB5C3CB, bevel: 0)
                }
                prism(CGRect(x: q.x + i * 39 - 22, y: q.y - 26, width: 44, height: 58),
                      from: 151, to: 159, base: 0x8297A8, cap: 0xA6B5BE, bevel: 4)
            }
            ring(at: CGPoint(x: q.x, y: q.y + 3), inner: 21, outer: 43, bottom: 153, top: DistrictRelief.umedaRoof - 1.5)
            ring(at: CGPoint(x: q.x, y: q.y + 3), inner: 41.8, outer: 43, bottom: 171.5, top: DistrictRelief.umedaRoof)
            for offset in [-5.0, 5.0] {
                let a = CGPoint(x: q.x - 29, y: q.y + offset + 7)
                let b = CGPoint(x: q.x + 8, y: q.y + offset - 9)
                ramp(from: a, to: b, low: 134, high: 157, halfWidth: 2.2)
            }
        }

        mutating func tokyoTower(at q: CGPoint) {
            let orange: UInt32 = 0xED6D38, ivory: UInt32 = 0xE9DAC3
            func square(_ halfWidth: Double, _ z: Double) -> [SIMD4<Float>] {
                [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map {
                    Self.point(q + CGPoint(x: $0.0 * halfWidth, y: $0.1 * halfWidth), z)
                }
            }
            func box(_ width: Double) -> CGRect {
                CGRect(x: q.x - width / 2, y: q.y - width / 2, width: width, height: width)
            }
            // FootTown, four 80 m-spaced feet, observation decks at 150 and 250 m, antenna to 333 m.
            prism(box(58), from: 0, to: 22, base: 0x594840, cap: 0x8D8B7F, bevel: 3)
            let elevations = [0.0, 18, 36, 55, 73, 92, 111, 130, 149, 165, 183, 201, 219, 238, 250, 263, 276]
            let halfWidths = [40.0, 34.7, 29.5, 24.8, 20.7, 17.2, 14.3, 12.1, 9.8, 8.6, 7.6, 6.8, 6, 5.1, 4.4, 3.8, 3.1]
            for level in 0..<(elevations.count - 1) {
                let bottom = square(halfWidths[level], elevations[level])
                let top = square(halfWidths[level + 1], elevations[level + 1])
                let color = (level / 2) % 2 == 0 ? orange : ivory
                let post = max(0.64, 2.1 - Double(level) * 0.08)
                for a in 0..<4 {
                    let b = (a + 1) % 4
                    beam(bottom[a], top[a], radius: post, color: color)
                    beam(bottom[a], bottom[b], radius: post * 0.46, color: color)
                    if level > 0 {
                        beam(bottom[a], top[b], radius: post * 0.43, color: color)
                        beam(bottom[b], top[a], radius: post * 0.43, color: color)
                    }
                }
            }
            for (z, width, depth) in [(150.0, 36.0, 13.0), (250, 17, 9)] {
                prism(box(width), from: z - depth / 2, to: z - 1, base: orange, cap: ivory, bevel: 2)
                prism(box(width - 1), from: z - 1, to: z + depth / 2, base: 0x354B56, cap: ivory, bevel: 2)
                let half = width / 2
                for i in -4...4 {
                    let offset = Double(i) * (half - 2) / 4
                    let a = q + CGPoint(x: offset, y: half - 0.4)
                    let b = q + CGPoint(x: half - 0.4, y: offset)
                    beam(Self.point(a, z), Self.point(a, z + depth / 2 - 0.7), radius: 0.38, color: ivory)
                    beam(Self.point(b, z), Self.point(b, z + depth / 2 - 0.7), radius: 0.38, color: ivory)
                }
            }
            for i in 0..<7 {
                let low = 276 + Double(i) * (57 / 7.0)
                let high = i == 6 ? 333 : 276 + Double(i + 1) * (57 / 7.0)
                beam(Self.point(q, low), Self.point(q, high), radius: 2 - Double(i) * 0.22, color: i % 2 == 0 ? orange : ivory)
            }
        }

        private mutating func beam(_ a: SIMD4<Float>, _ b: SIMD4<Float>, radius: Double, color: UInt32) {
            let d = normalize(SIMD3(b.x - a.x, b.y - a.y, b.z - a.z))
            let reference = abs(d.z) > 0.96 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 0, 1)
            let u = SIMD4(normalize(cross(d, reference)) * Float(radius), 0)
            let v = SIMD4(cross(d, SIMD3(u.x, u.y, u.z)), 0)
            let n = [u + v, u - v, -u - v, -u + v]
            for i in 0..<4 {
                let j = (i + 1) % 4
                quad(a + n[i], a + n[j], b + n[j], b + n[i], Self.color(color, gain: i == 1 ? 0.76 : 1))
            }
        }

        mutating func prism(_ r: CGRect, from base: Double, to top: Double, base color: UInt32, cap: UInt32, bevel: Double = 0) {
            let b = min(bevel, r.width * 0.33, r.height * 0.33)
            let footprint = b > 0 ?
                [CGPoint(x: r.minX + b, y: r.minY), CGPoint(x: r.maxX - b, y: r.minY),
                 CGPoint(x: r.maxX, y: r.minY + b), CGPoint(x: r.maxX, y: r.maxY - b),
                 CGPoint(x: r.maxX - b, y: r.maxY), CGPoint(x: r.minX + b, y: r.maxY),
                 CGPoint(x: r.minX, y: r.maxY - b), CGPoint(x: r.minX, y: r.minY + b)] :
                [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                 CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
            let crown = footprint.map { Self.point($0, top) }
            let floor = footprint.map { Self.point($0, base) }
            for i in footprint.indices {
                let j = (i + 1) % footprint.count
                let edge = footprint[j] - footprint[i]
                let direction = atan2(edge.y, edge.x)
                let lit = 0.86 + 0.18 * cos(direction - 0.65)
                quad(floor[i], floor[j], crown[j], crown[i], Self.color(color, gain: lit))
            }
            for i in 1..<(crown.count - 1) { triangle(crown[0], crown[i], crown[i + 1], Self.color(cap)) }
        }

        mutating func windows(_ r: CGRect, z: Double, top: Double, stride spacing: Double, shift: Int, special: Bool) {
            let levels = max(0, min(special ? 39 : 13, Int((top - z) / spacing)))
            let columns = max(2, min(7, Int(r.width / (special ? 5 : 10))))
            let pitch = (r.width - 7) / Double(columns)
            for floor in 0..<levels {
                for i in 0..<columns where special || (shift + floor + i * 2) % 3 != 0 {
                    let x = r.minX + 3.5 + Double(i) * pitch
                    let y = r.maxY + 0.42
                    let h = z + Double(floor) * spacing + (special ? 0.6 : 2.5)
                    let w = max(1, pitch * 0.73)
                    let c = Self.color(windowColors[(shift + floor * 5 + i * 3) % windowColors.count], gain: special ? 1.14 : 0.82)
                    let top = h + (special ? 2.5 : 3.4)
                    quad(Self.point(CGPoint(x: x, y: y), h), Self.point(CGPoint(x: x + w, y: y), h),
                         Self.point(CGPoint(x: x + w, y: y), top), Self.point(CGPoint(x: x, y: y), top), c)
                    if special {
                        let xx = r.maxX + 0.47
                        let yy = r.minY + 3 + Double(i) * (r.height - 6) / Double(columns)
                        quad(Self.point(CGPoint(x: xx, y: yy), h), Self.point(CGPoint(x: xx, y: yy + w), h),
                             Self.point(CGPoint(x: xx, y: yy + w), top), Self.point(CGPoint(x: xx, y: yy), top), c)
                    }
                }
            }
        }

        mutating func ring(at q: CGPoint, inner: Double, outer: Double, bottom: Double, top: Double) {
            let count = 48
            for i in 0..<count {
                func around(_ n: Int, _ r: Double) -> CGPoint {
                    let angle = Double(n) * 2 * .pi / Double(count)
                    return q + CGPoint(x: cos(angle) * r, y: sin(angle) * r)
                }
                let a = around(i, outer), b = around(i + 1, outer)
                let c = around(i + 1, inner), d = around(i, inner)
                quad(Self.point(a, top), Self.point(b, top), Self.point(c, top), Self.point(d, top), Self.color(0xB6C9D3))
                quad(Self.point(a, bottom), Self.point(b, bottom), Self.point(b, top), Self.point(a, top), Self.color(0x7694A8))
                quad(Self.point(d, bottom), Self.point(c, bottom), Self.point(c, top), Self.point(d, top), Self.color(0x5D7589))
                quad(Self.point(a, bottom), Self.point(d, bottom), Self.point(c, bottom), Self.point(b, bottom), Self.color(0x65778D))
            }
        }

        mutating func ramp(from a: CGPoint, to b: CGPoint, low: Double, high: Double, halfWidth: Double) {
            let delta = b - a
            let normal = CGPoint(x: -delta.y, y: delta.x) * (halfWidth / hypot(delta.x, delta.y))
            let p = Self.point(a + normal, low), q = Self.point(b + normal, high)
            let r = Self.point(b - normal, high), s = Self.point(a - normal, low)
            quad(p, q, r, s, Self.color(0xA1BFCB))
            let drop = SIMD4<Float>(0, 0, -3.4, 0)
            quad(p, p + drop, q + drop, q, Self.color(0x7695AA))
            quad(s, s + drop, r + drop, r, Self.color(0x627C92))
        }

        private static func point(_ p: CGPoint, _ height: Double) -> SIMD4<Float> {
            SIMD4(Float(p.x), -Float(p.y), Float(height), 1)
        }

        private static func color(_ rgb: UInt32, gain: Double = 1) -> SIMD4<Float> {
            func channel(_ shift: UInt32) -> Float { Float(min(Double((rgb >> shift) & 0xFF) * gain / 255, 1)) }
            return SIMD4(channel(16), channel(8), channel(0), 1)
        }

        private mutating func triangle(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>, _ color: SIMD4<Float>) {
            vertices.append(Vertex(point: a, color: color))
            vertices.append(Vertex(point: b, color: color))
            vertices.append(Vertex(point: c, color: color))
        }

        private mutating func quad(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>, _ d: SIMD4<Float>, _ color: SIMD4<Float>) {
            triangle(a, b, c, color)
            triangle(a, c, d, color)
        }
    }
}

private final class DistrictMetal: @unchecked Sendable {
    static let shared = DistrictMetal()
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let antialiasingPipeline: MTLRenderPipelineState?
    let depth: MTLDepthStencilState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.shader, options: nil) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "buildings")
        descriptor.fragmentFunction = library.makeFunction(name: "facade")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.depthAttachmentPixelFormat = .depth32Float
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        descriptor.rasterSampleCount = 4
        let antialiasingPipeline = device.supportsFamily(.apple4) && device.supportsTextureSampleCount(4)
            ? try? device.makeRenderPipelineState(descriptor: descriptor) : nil
        let state = MTLDepthStencilDescriptor()
        state.depthCompareFunction = .lessEqual
        state.isDepthWriteEnabled = true
        guard let depth = device.makeDepthStencilState(descriptor: state) else { return nil }
        self.device = device
        self.queue = queue
        self.pipeline = pipeline
        self.antialiasingPipeline = antialiasingPipeline
        self.depth = depth
    }

    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Vertex { float4 point, color; };
    struct Camera { float4 origin, right, down, toward, viewport; };
    struct Output { float4 position [[position]]; float4 color; };
    vertex Output buildings(uint id [[vertex_id]], const device Vertex *v [[buffer(0)]],
                            constant Camera &c [[buffer(1)]]) {
        float3 p = v[id].point.xyz - c.origin.xyz;
        const float x = dot(p,c.right.xyz) * c.viewport.x;
        const float y = -dot(p,c.down.xyz) * c.viewport.y;
        const float z = 0.5 - dot(p,c.toward.xyz) / 26000.0;
        return {float4(x,y,z,1), v[id].color};
    }
    fragment float4 facade(Output v [[stage_in]]) { return v.color; }
    """
}

struct DistrictReliefLayer: NSViewRepresentable {
    let world: DistrictRelief
    let center: CGPoint
    let zoom: Double
    let heading: Double
    let pitch: Double
    let viewport: CGSize
    let visible: CGRect
    let fullscreen: Bool

    func makeCoordinator() -> Drawer { Drawer() }

    func makeNSView(context: Context) -> DrawableView {
        let view = DrawableView(frame: .zero, device: DistrictMetal.shared?.device)
        view.colorPixelFormat = .bgra8Unorm
        view.autoResizeDrawable = false
        view.framebufferOnly = true
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: DrawableView, context: Context) {
        let drawer = context.coordinator
        let frame = Camera(center: center, zoom: zoom, heading: heading, pitch: pitch, viewport: viewport, visible: visible)
        guard drawer.world !== world || drawer.camera != frame || drawer.fullscreen != fullscreen else { return }
        drawer.world = world
        drawer.camera = frame
        drawer.fullscreen = fullscreen
        view.needsDisplay = true
    }

    /// Keep projection in points, with a drawable covering every backing pixel of the view.
    final class DrawableView: MTKView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            resizeDrawable()
        }

        override func layout() {
            super.layout()
            resizeDrawable()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            resizeDrawable()
        }

        private func resizeDrawable() {
            guard window != nil else { return }
            let pixels = convertToBacking(bounds).size
            let size = CGSize(width: pixels.width.rounded(), height: pixels.height.rounded())
            guard size.width > 0, size.height > 0, drawableSize != size else { return }
            drawableSize = size
            needsDisplay = true
        }
    }

    struct Camera: Equatable {
        let center: CGPoint
        let zoom: Double
        let heading: Double
        let pitch: Double
        let viewport: CGSize
        let visible: CGRect

        func uniform() -> Uniform {
            let c = Float(cos(heading)), s = Float(sin(heading))
            let p = Float(pitch), w = sqrt(max(0, 1 - p * p))
            return Uniform(origin: SIMD4(Float(center.x), -Float(center.y), 0, 0),
                           right: SIMD4(c, s, 0, 0), down: SIMD4(s * p, -c * p, -w, 0),
                           toward: SIMD4(s * w, -c * w, p, 0),
                           viewport: SIMD4(Float(2 * zoom / max(viewport.width, 1)),
                                           Float(2 * zoom / max(viewport.height, 1)), 0, 0))
        }
    }

    struct Uniform {
        let origin: SIMD4<Float>
        let right: SIMD4<Float>
        let down: SIMD4<Float>
        let toward: SIMD4<Float>
        let viewport: SIMD4<Float>
    }

    final class Drawer: NSObject, MTKViewDelegate {
        var world: DistrictRelief?
        var camera: Camera?
        var fullscreen = false
        private var targets: Targets?

        private struct Targets {
            let width: Int
            let height: Int
            let fullscreen: Bool
            let color: MTLTexture?
            let depth: MTLTexture

            init?(width: Int, height: Int, fullscreen: Bool, gpu: DistrictMetal) {
                self.width = width
                self.height = height
                self.fullscreen = fullscreen
                func texture(_ format: MTLPixelFormat, samples: Int) -> MTLTexture? {
                    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width,
                                                                              height: height, mipmapped: false)
                    descriptor.textureType = samples == 1 ? .type2D : .type2DMultisample
                    descriptor.sampleCount = samples
                    descriptor.storageMode = gpu.device.supportsFamily(.apple4) ? .memoryless : .private
                    descriptor.usage = .renderTarget
                    return gpu.device.makeTexture(descriptor: descriptor)
                }
                if fullscreen, gpu.antialiasingPipeline != nil,
                   let color = texture(.bgra8Unorm, samples: 4), let depth = texture(.depth32Float, samples: 4) {
                    self.color = color
                    self.depth = depth
                } else {
                    guard let depth = texture(.depth32Float, samples: 1) else { return nil }
                    color = nil
                    self.depth = depth
                }
            }

            func renderPass(for drawable: MTLTexture) -> MTLRenderPassDescriptor {
                let pass = MTLRenderPassDescriptor()
                let attachment = pass.colorAttachments[0]!
                attachment.texture = color ?? drawable
                attachment.resolveTexture = color == nil ? nil : drawable
                attachment.loadAction = .clear
                attachment.clearColor = MTLClearColorMake(0, 0, 0, 0)
                attachment.storeAction = color == nil ? .store : .multisampleResolve
                pass.depthAttachment.texture = depth
                pass.depthAttachment.loadAction = .clear
                pass.depthAttachment.clearDepth = 1
                pass.depthAttachment.storeAction = .dontCare
                return pass
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let gpu = DistrictMetal.shared, let world, let camera, let drawable = view.currentDrawable else { return }
            let texture = drawable.texture
            if targets?.width != texture.width || targets?.height != texture.height || targets?.fullscreen != fullscreen {
                targets = Targets(width: texture.width, height: texture.height, fullscreen: fullscreen, gpu: gpu)
                if fullscreen, let targets {
                    SyncLog.shared?.write("fullscreen Japan 3D drawable: \(texture.width) × \(texture.height) px, \(targets.depth.sampleCount)× MSAA")
                }
            }
            guard let targets, let command = gpu.queue.makeCommandBuffer(),
                  let encoder = command.makeRenderCommandEncoder(descriptor: targets.renderPass(for: texture)) else { return }
            var uniform = camera.uniform()
            let pipeline = targets.color.flatMap { _ in gpu.antialiasingPipeline } ?? gpu.pipeline
            encoder.setRenderPipelineState(pipeline)
            encoder.setDepthStencilState(gpu.depth)
            encoder.setVertexBytes(&uniform, length: MemoryLayout<Uniform>.stride, index: 1)
            let field = camera.visible.insetBy(dx: -250, dy: -310)
            for chunk in world.chunks where field.intersects(chunk.bounds) {
                guard let buffer = chunk.buffer else { continue }
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: chunk.count)
            }
            encoder.endEncoding()
            command.present(drawable)
            command.commit()
        }
    }
}
