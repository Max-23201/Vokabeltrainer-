import UIKit
import Vision
import XCTest
@testable import Lichtung

/// Probe der Gesichtserkennung mit einem Bild von außen. Läuft nur, wenn `BILD` gesetzt ist.
final class GesichterTests: XCTestCase {
    private func report(_ text: String) { print("MESSUNG \(text)") }

    func testGesichter() throws {
        let path = ProcessInfo.processInfo.environment["BILD"] ?? ""
        try XCTSkipIf(path.isEmpty, "Nur mit BILD=…")
        let image = try XCTUnwrap(UIImage(contentsOfFile: path)), photo = try XCTUnwrap(ShotReader.upright(image, side: 1000))
        let size = CGSize(width: photo.width, height: photo.height), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let faces = ShotReader.faces(in: photo)
        report("Gesichter \(faces.count) \(faces)")
        report("Bewertung \(FaceLook.summary(faces)), Schärfe \(ShotReader.sharpness(of: photo, side: 512)), im Gesicht \(ShotReader.faceSharpness(of: photo, faces))")
        let small = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90), format: format).image { _ in image.draw(in: CGRect(x: 0, y: 0, width: 90, height: 90)) }
        let blurred = UIGraphicsImageRenderer(size: size, format: format).image { _ in small.draw(in: CGRect(origin: .zero, size: size)) }
        let soft = try XCTUnwrap(blurred.cgImage), softFaces = ShotReader.faces(in: soft)
        report("Unscharf: \(softFaces), \(FaceLook.summary(softFaces)), Schärfe \(ShotReader.sharpness(of: soft, side: 512)), im Gesicht \(ShotReader.faceSharpness(of: soft, softFaces))")
        let sketch = ShotReader.sketch(of: photo), other = ShotReader.sketch(of: soft)
        report("Motiv: \(sketch.count) Werte")
        if !sketch.isEmpty, !other.isEmpty {
            var a = try XCTUnwrap(Fingerprint(rgba: XCTUnwrap(PixelGrid(image: image, columns: Fingerprint.columns, rows: Fingerprint.rows)).rgba)), b = a
            a.sketch = sketch
            b.sketch = other
            report("Abstand scharf zu unscharf \(String(describing: a.sketchDistance(to: b)))")
        }
        let search = VNDetectFaceRectanglesRequest()
        do { try VNImageRequestHandler(cgImage: photo).perform([search]) } catch { report("Ohne Umweg: \(error)") }
        report("Ohne Umweg: \(search.results?.count ?? -1)")
    }

    /// Wie weit liegen Fotos desselben Motivs auseinander, wie weit fremde?
    func testMotive() throws {
        let folder = ProcessInfo.processInfo.environment["FOTOS"] ?? ""
        try XCTSkipIf(folder.isEmpty, "Nur mit FOTOS=…")
        var prints: [(name: String, print: Fingerprint)] = []
        for file in try FileManager.default.contentsOfDirectory(atPath: folder).sorted() where file.hasSuffix(".jpg") && !file.hasPrefix("screen") {
            guard let image = UIImage(contentsOfFile: folder + "/" + file), let small = ShotReader.upright(image, side: 300),
                  let grid = PixelGrid(image: UIImage(cgImage: small), columns: Fingerprint.columns, rows: Fingerprint.rows), var print = Fingerprint(rgba: grid.rgba) else { continue }
            print.sketch = ShotReader.sketch(of: small)
            print.isSketched = true
            prints.append((String(file.dropLast(4)), print))
        }
        var pairs: [(text: String, motif: Double, layout: Double, isSame: Bool)] = []
        for (i, a) in prints.enumerated() {
            for b in prints[(i + 1)...] {
                guard let motif = a.print.sketchDistance(to: b.print) else { continue }
                let layout = a.print.layoutDistance(to: b.print, ignoringExposure: true)
                let isSame = a.name.components(separatedBy: "_").dropLast() == b.name.components(separatedBy: "_").dropLast()
                pairs.append(("\(a.name)/\(b.name)", motif, layout, isSame))
            }
        }
        func line(_ p: (text: String, motif: Double, layout: Double, isSame: Bool)) -> String { String(format: "%@ %.2f/%.0f", p.text, p.motif, p.layout) }
        for isSame in [true, false] {
            let part = pairs.filter { $0.isSame == isSame }.sorted { $0.motif < $1.motif }
            for start in [0, 12, 24] where start < part.count {
                report("\(isSame ? "gleich" : "fremd") \(part.count): " + part[start..<min(start + 12, part.count)].map(line).joined(separator: ", "))
            }
        }
    }
}
