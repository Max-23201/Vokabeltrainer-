import Metal
import QuartzCore
import UIKit
import simd

/// Zeichnet Fotos, die zu Staub zerfallen, Körner, die Zahlen formen, und Licht.
final class DustRenderer: @unchecked Sendable {
    /// Aussehen einer Karte in einem einzelnen Bild
    struct Card {
        var center = CGPoint.zero
        var size = CGSize.zero
        var offset = CGPoint.zero
        var rotation = SIMD3<Double>.zero
        var scale = 1.0
        /// 0 = Foto ist heil, 1 = alles ist Staub
        var progress = 0.0
        var seed = 0.0
        var radius = 26.0
        var brightness = 1.0
        var light = 0.0
        var gloss = 2.0
        var alpha = 1.0
        var quarterTurns = 0
    }

    struct Mote {
        var position: CGPoint
        var seed: Float
        var birth: Float
        var color: SIMD3<Float>
    }

    struct Finger {
        var position = CGPoint(x: -999, y: -999)
        var strength = 0.0
    }

    /// Ein Zeichendurchgang
    final class Pass {
        fileprivate let encoder: MTLRenderCommandEncoder
        fileprivate let renderer: DustRenderer
        let size: CGSize
        let scale: CGFloat
        let time: Double

        fileprivate init(encoder: MTLRenderCommandEncoder, renderer: DustRenderer, size: CGSize, scale: CGFloat, time: Double) {
            self.encoder = encoder
            self.renderer = renderer
            self.size = size
            self.scale = scale
            self.time = time
        }
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    private let cardPipeline: MTLRenderPipelineState
    private let grainPipeline: MTLRenderPipelineState
    private let motePipeline: MTLRenderPipelineState
    private let lightPipeline: MTLRenderPipelineState
    private let blank: MTLTexture

    enum Failure: Error { case noDevice, missingFunction(String) }

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw Failure.noDevice }
        self.device = device
        self.queue = queue
        let library = try device.makeLibrary(source: DustShaders.source, options: nil)

        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            guard let v = library.makeFunction(name: vertex) else { throw Failure.missingFunction(vertex) }
            guard let f = library.makeFunction(name: fragment) else { throw Failure.missingFunction(fragment) }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = v
            descriptor.fragmentFunction = f
            let target = descriptor.colorAttachments[0]!
            target.pixelFormat = .bgra8Unorm
            target.isBlendingEnabled = true
            target.sourceRGBBlendFactor = .one
            target.sourceAlphaBlendFactor = .one
            target.destinationRGBBlendFactor = .oneMinusSourceAlpha
            target.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        cardPipeline = try pipeline("cardVertex", "cardFragment")
        grainPipeline = try pipeline("grainVertex", "grainFragment")
        motePipeline = try pipeline("moteVertex", "moteFragment")
        lightPipeline = try pipeline("lightVertex", "lightFragment")

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        guard let blank = device.makeTexture(descriptor: descriptor) else { throw Failure.noDevice }
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](arrayLiteral: 58, 54, 52, 255), bytesPerRow: 4)
        self.blank = blank
    }

    /// Zeichnet ein Bild in `target`. Der Aufrufer legt im `body` fest, was zu sehen ist.
    func encode(into target: MTLTexture, commands: MTLCommandBuffer, size: CGSize, scale: CGFloat, time: Double, body: (Pass) -> Void) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        body(Pass(encoder: encoder, renderer: self, size: size, scale: scale, time: time))
        encoder.endEncoding()
    }

    func makeBuffer(_ values: [Float]) -> MTLBuffer? {
        guard !values.isEmpty else { return nil }
        return values.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared) }
    }

    /// Wandelt ein Bild in eine Textur um. Läuft auch abseits des Hauptthreads.
    func makeTexture(from image: UIImage) -> MTLTexture? {
        let width = Int((image.size.width * image.scale).rounded()), height = Int((image.size.height * image.scale).rounded())
        guard width > 0, height > 0, width <= 8192, height <= 8192,
              let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(UIColor.black.cgColor)
        context.fill(rect)
        context.interpolationQuality = .none
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        image.draw(in: rect)
        UIGraphicsPopContext()

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        guard let bytes = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: context.bytesPerRow)
        if texture.mipmapLevelCount > 1, let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
        }
        return texture
    }
}

private extension CGPoint {
    var simd: SIMD2<Float> { SIMD2(Float(x), Float(y)) }
}

private extension CGSize {
    var simd: SIMD2<Float> { SIMD2(Float(width), Float(height)) }
}

extension DustRenderer.Pass {
    private struct CardUniforms {
        var viewSize: SIMD4<Float>
        var centerOffset: SIMD4<Float>
        var grid: SIMD4<Float>
        var uv: SIMD4<Float>
        var rotation: SIMD4<Float>
        var state: SIMD4<Float>
        var look: SIMD4<Float>
    }

    func draw(_ card: DustRenderer.Card, texture: MTLTexture?) {
        guard card.size.width > 1, card.size.height > 1, card.alpha > 0.002 else { return }
        // Solange das Foto heil ist, reichen grobe Kacheln.
        let grain = card.progress > 0.0005 ? 2.7 : 40.0
        let columns = max(1, (card.size.width / grain).rounded()), rows = max(1, (card.size.height / grain).rounded())
        var uniforms = CardUniforms(
            viewSize: SIMD4(lowHalf: size.simd, highHalf: card.size.simd),
            centerOffset: SIMD4(lowHalf: card.center.simd, highHalf: card.offset.simd),
            grid: SIMD4(Float(columns), Float(rows), Float(1.2 / scale), Float(card.quarterTurns)),
            uv: SIMD4(0, 0, 1, 1),
            rotation: SIMD4(Float(card.rotation.x), Float(card.rotation.y), Float(card.rotation.z), Float(card.scale)),
            state: SIMD4(Float(card.progress), Float(time), Float(card.seed), Float(card.radius)),
            look: SIMD4(Float(card.brightness), Float(card.light), Float(card.gloss), Float(card.alpha))
        )
        encoder.setRenderPipelineState(renderer.cardPipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<CardUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CardUniforms>.stride, index: 0)
        encoder.setFragmentTexture(texture ?? renderer.blank, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Int(columns * rows))
    }

    /// `grains`: je Korn elf Werte (Start xy, Ziel xy, Farbe rgb, Zufall 1–4)
    func draw(grains: MTLBuffer, count: Int, time grainTime: Double, size grainSize: Double, gather: Double, scatter: Double, fingers: [DustRenderer.Finger]) {
        guard count > 0 else { return }
        var scene = [SIMD4<Float>](repeating: .zero, count: 8)
        scene[0] = SIMD4(Float(size.width), Float(size.height), Float(grainTime), Float(scale))
        scene[1] = SIMD4(Float(grainSize), Float(gather), Float(scatter), 0)
        for (i, finger) in fingers.prefix(6).enumerated() {
            scene[2 + i] = SIMD4(Float(finger.position.x), Float(finger.position.y), Float(finger.strength), 0)
        }
        encoder.setRenderPipelineState(renderer.grainPipeline)
        encoder.setVertexBuffer(grains, offset: 0, index: 0)
        encoder.setVertexBytes(scene, length: MemoryLayout<SIMD4<Float>>.stride * scene.count, index: 1)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
    }

    func draw(motes: MTLBuffer, count: Int, light: Double, alpha: Double) {
        guard count > 0, alpha > 0.002 else { return }
        var scene = [SIMD4(Float(size.width), Float(size.height), Float(time), Float(scale)), SIMD4(Float(light), Float(alpha), 0, 0)]
        encoder.setRenderPipelineState(renderer.motePipeline)
        encoder.setVertexBuffer(motes, offset: 0, index: 0)
        encoder.setVertexBytes(&scene, length: MemoryLayout<SIMD4<Float>>.stride * scene.count, index: 1)
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
    }

    func drawLight(right: Double, left: Double) {
        guard right > 0.002 || left > 0.002 else { return }
        var uniforms = [SIMD4(Float(size.width), Float(size.height), Float(time), 0), SIMD4(Float(right), Float(left), 0, 0)]
        encoder.setRenderPipelineState(renderer.lightPipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SIMD4<Float>>.stride * uniforms.count, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
}
