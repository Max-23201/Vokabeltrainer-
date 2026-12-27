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
        // Augen zu: hautfarbene Balken über beide Augen
        let faces = ShotReader.faces(in: photo)
        report("Gesichter \(faces.count) \(faces)")
        report("Bewertung \(FaceLook.summary(faces)), Schärfe \(ShotReader.sharpness(of: photo, side: 512))")
        let small = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90), format: format).image { _ in image.draw(in: CGRect(x: 0, y: 0, width: 90, height: 90)) }
        let blurred = UIGraphicsImageRenderer(size: size, format: format).image { _ in small.draw(in: CGRect(origin: .zero, size: size)) }
        let soft = try XCTUnwrap(blurred.cgImage), softFaces = ShotReader.faces(in: soft)
        report("Unscharf: \(softFaces), \(FaceLook.summary(softFaces)), Schärfe \(ShotReader.sharpness(of: soft, side: 512))")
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
}
