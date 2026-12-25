import Metal
import UIKit
import XCTest
@testable import Lichtung

/// Prüft den Staub auf der Grafikkarte: heil, zerfallen, wieder heil.
final class DustTests: XCTestCase {
    private var renderer: DustRenderer!
    private let size = CGSize(width: 120, height: 160)

    override func setUpWithError() throws {
        try XCTSkipIf(MTLCreateSystemDefaultDevice() == nil, "Dieser Rechner stellt dem Simulator kein Metal bereit.")
        renderer = try DustRenderer()
    }

    private func photo() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 90, height: 120), format: format).image { context in
            UIColor(red: 0.1, green: 0.6, blue: 0.8, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 90, height: 60))
            UIColor(red: 0.9, green: 0.7, blue: 0.3, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 60, width: 90, height: 60))
        }
    }

    private func pixels(_ body: (DustRenderer.Pass) -> Void) throws -> [UInt8] {
        let width = Int(size.width) * 2, height = Int(size.height) * 2
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        let target = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        let commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        renderer.encode(into: target, commands: commands, size: size, scale: 2, time: 1, body: body)
        let length = width * height * 4
        let buffer = try XCTUnwrap(renderer.device.makeBuffer(length: length, options: .storageModeShared))
        let blit = try XCTUnwrap(commands.makeBlitCommandEncoder())
        blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: width, height: height, depth: 1),
                  to: buffer, destinationOffset: 0, destinationBytesPerRow: width * 4, destinationBytesPerImage: length)
        blit.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        XCTAssertNil(commands.error)
        return Array(UnsafeBufferPointer(start: buffer.contents().bindMemory(to: UInt8.self, capacity: length), count: length))
    }

    private func card(dust: Double) -> DustRenderer.Card {
        var card = DustRenderer.Card()
        card.center = CGPoint(x: 60, y: 80)
        card.size = CGSize(width: 90, height: 120)
        card.radius = 8
        card.progress = dust
        card.seed = 3
        return card
    }

    /// Anteil der Bildpunkte, die etwas zeigen
    private func coverage(_ pixels: [UInt8]) -> Double {
        var filled = 0
        for i in stride(from: 3, to: pixels.count, by: 4) where pixels[i] > 20 { filled += 1 }
        return Double(filled) / Double(pixels.count / 4)
    }

    func testFotoZerfaelltUndHeilt() throws {
        let texture = try XCTUnwrap(renderer.makeTexture(from: photo()))
        let whole = try pixels { $0.draw(card(dust: 0), texture: texture) }
        let half = try pixels { $0.draw(card(dust: 0.5), texture: texture) }
        let gone = try pixels { $0.draw(card(dust: 1), texture: texture) }
        let healed = try pixels { $0.draw(card(dust: 0), texture: texture) }

        XCTAssertEqual(coverage(whole), 90.0 * 120 / (120 * 160), accuracy: 0.02)
        XCTAssertLessThan(coverage(half), coverage(whole) * 0.95)
        XCTAssertGreaterThan(coverage(half), 0.05)
        XCTAssertLessThan(coverage(gone), 0.002)
        XCTAssertEqual(whole, healed)
    }

    func testFotoStehtRichtigHerum() throws {
        let texture = try XCTUnwrap(renderer.makeTexture(from: photo()))
        let image = try pixels { $0.draw(card(dust: 0), texture: texture) }
        func color(_ x: Int, _ y: Int) -> (blue: UInt8, red: UInt8) {
            let i = (y * 2 * Int(size.width) * 2 + x * 2) * 4
            return (image[i], image[i + 2])
        }
        XCTAssertGreaterThan(color(60, 40).blue, color(60, 40).red, "oben ist das Bild blau")
        XCTAssertGreaterThan(color(60, 120).red, color(60, 120).blue, "unten ist das Bild gelb")
    }

    func testRechtsLeuchtetEs() throws {
        let image = try pixels { $0.drawLight(right: 1, left: 0) }
        let row = Int(size.height) * Int(size.width) * 2 * 4
        XCTAssertGreaterThan(Int(image[row + (Int(size.width) * 2 - 4) * 4 + 2]), Int(image[row + 8 + 2]) + 40)
    }

    func testKoernerFormenBuchstaben() throws {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 60)
        let source = GrainSwarm.Source(frame: CGRect(x: 0, y: 100, width: 120, height: 60)) { _, _ in SIMD3(1, 1, 1) }
        let swarm = try XCTUnwrap(GrainSwarm.make(renderer: renderer, size: size, lines: [("42", rect)], sources: [source], darkens: false))
        let image = try pixels { $0.draw(grains: swarm.buffer, count: swarm.count, time: 10, size: 1.2, gather: 1, scatter: 0, fingers: []) }
        var inside = 0, outside = 0
        for y in 0..<Int(size.height) * 2 {
            for x in 0..<Int(size.width) * 2 where image[(y * Int(size.width) * 2 + x) * 4 + 3] > 60 {
                if rect.insetBy(dx: -3, dy: -3).contains(CGPoint(x: Double(x) / 2, y: Double(y) / 2)) { inside += 1 } else { outside += 1 }
            }
        }
        XCTAssertGreaterThan(inside, 2000)
        XCTAssertLessThan(Double(outside), Double(inside) * 0.01)
    }
}

final class VideoTests: XCTestCase {
    func testDrehungAusDerAufnahme() {
        XCTAssertEqual(VideoFeed.quarterTurns(of: .identity), 0)
        XCTAssertEqual(VideoFeed.quarterTurns(of: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)), 1)
        XCTAssertEqual(VideoFeed.quarterTurns(of: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080)), 2)
        XCTAssertEqual(VideoFeed.quarterTurns(of: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920)), 3)
    }
}

final class PixelGridTests: XCTestCase {
    /// Links oben rot, rechts unten blau: Das Raster darf weder gespiegelt noch gedreht sein.
    func testRasterStehtRichtigHerum() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 120), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 90, height: 120))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 45, height: 60))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 45, y: 60, width: 45, height: 60))
        }
        let grid = try XCTUnwrap(PixelGrid(image: image, columns: 24, rows: 32))
        let topLeft = grid.color(0.2, 0.2), bottomRight = grid.color(0.8, 0.8), topRight = grid.color(0.8, 0.2)
        XCTAssertGreaterThan(topLeft.x, 0.9)
        XCTAssertLessThan(topLeft.z, 0.3)
        XCTAssertGreaterThan(bottomRight.z, 0.9)
        XCTAssertLessThan(bottomRight.x, 0.3)
        XCTAssertGreaterThan(topRight.y, 0.9)
        XCTAssertNotNil(grid.glow())
    }
}
