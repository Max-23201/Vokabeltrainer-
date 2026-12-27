// Vorübergehende Messung: Wie weit liegen Motive mit der echten Bildanalyse auseinander?
import AppKit
import CoreImage
import CoreML
import Foundation
import Vision

func load(_ path: String, side: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

func pixels(_ image: CGImage, _ width: Int, _ height: Int) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return data
}

func prepare(_ request: VNRequest, cpu: Bool) {
    guard cpu else { return }
    for device in MLComputeDevice.allComputeDevices { if case .cpu = device { request.setComputeDevice(device, for: .main) } }
}

func describe(_ image: CGImage, cpu: Bool) -> [Float] {
    let request = VNGenerateImageFeaturePrintRequest()
    request.revision = VNGenerateImageFeaturePrintRequestRevision2
    request.imageCropAndScaleOption = .scaleFill
    prepare(request, cpu: cpu)
    do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { print("MESSUNG Fehler \(error)") }
    guard let result = request.results?.first, result.elementType == .float else { return [] }
    var values = [Float](repeating: 0, count: result.elementCount)
    _ = values.withUnsafeMutableBytes { result.data.copyBytes(to: $0) }
    return values
}

func distance(_ a: [Float], _ b: [Float]) -> Double {
    var dot = 0.0, x = 0.0, y = 0.0
    for i in a.indices { dot += Double(a[i] * b[i]); x += Double(a[i] * a[i]); y += Double(b[i] * b[i]) }
    return max(0, 2 - 2 * dot / (x * y).squareRoot()).squareRoot()
}

struct Entry { var name: String; var group: String; var isReal: Bool; var values: [Float]; var print: Fingerprint }

let isCPU = CommandLine.arguments[1] == "cpu"
var entries: [Entry] = []
func add(_ image: CGImage, _ name: String, _ group: String, isReal: Bool) {
    guard var print = Fingerprint(rgba: pixels(image, Fingerprint.columns, Fingerprint.rows)) else { return }
    let values = describe(image, cpu: isCPU)
    print.sketch = Fingerprint.sketch(of: values)
    entries.append(Entry(name: name, group: group, isReal: isReal, values: values, print: print))
}
for path in CommandLine.arguments.dropFirst(2).sorted() {
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent, isReal = !path.contains("Testmedien")
    guard !name.hasPrefix("screen"), let image = load(path, side: 300) else { continue }
    guard isReal else {
        let parts = name.components(separatedBy: "_")
        add(image, name, parts.count > 1 ? parts.dropLast().joined(separator: "_") : name, isReal: false)
        continue
    }
    let group = name.trimmingCharacters(in: CharacterSet(charactersIn: "LRAB0123456789"))
    add(image, name, group, isReal: true)
    // Dieselbe Szene mit bewegter Kamera: verschobene, größere Ausschnitte
    let w = Double(image.width), h = Double(image.height)
    for (n, crop) in [(0.0, 0.0, 0.9), (0.1, 0.1, 0.9), (0.0, 0.15, 0.8), (0.2, 0.0, 0.8), (0.15, 0.15, 0.7)].enumerated() {
        if let part = image.cropping(to: CGRect(x: crop.0 * w, y: crop.1 * h, width: crop.2 * w, height: crop.2 * h).integral) { add(part, name + "+\(n)", group, isReal: true) }
    }
}

struct Pair { var text: String; var full: Double; var short: Double; var layout: Double; var isSame: Bool; var isReal: Bool }
var pairs: [Pair] = []
for (i, a) in entries.enumerated() {
    for b in entries[(i + 1)...] where !a.values.isEmpty && !b.values.isEmpty {
        pairs.append(Pair(text: "\(a.name)/\(b.name)", full: distance(a.values, b.values), short: a.print.sketchDistance(to: b.print) ?? 9,
                          layout: a.print.layoutDistance(to: b.print, ignoringExposure: true), isSame: a.group == b.group, isReal: a.isReal && b.isReal))
    }
}
print("MESSUNG \(isCPU ? "CPU" : "frei") Einträge \(entries.count), Länge \(entries.first?.values.count ?? 0), Paare \(pairs.count)")
func line(_ p: Pair) -> String { String(format: "%@ %.2f~%.2f/%.0f", p.text, p.full, p.short, p.layout) }
func spread(_ values: [Double]) -> String {
    let s = values.sorted()
    guard !s.isEmpty else { return "-" }
    return [0, 0.01, 0.05, 0.25, 0.5, 0.75, 0.95, 1].map { String(format: "%.2f", s[min(s.count - 1, Int(Double(s.count) * $0))]) }.joined(separator: " ")
}
for (name, isSame, isReal) in [("gleich, echt", true, true), ("gleich, gerendert", true, false), ("fremd, echt", false, true), ("fremd, übrige", false, false)] {
    let part = pairs.filter { $0.isSame == isSame && $0.isReal == isReal }
    print("MESSUNG \(name) \(part.count): Abstand \(spread(part.map(\.full))) | verdichtet \(spread(part.map(\.short))) | Aufteilung \(spread(part.map(\.layout)))")
    let worst = part.sorted { isSame ? $0.full > $1.full : $0.full < $1.full }.prefix(16)
    print("MESSUNG    " + worst.map(line).joined(separator: ", "))
}

// Gesichter, scharf und unscharf
let context = CIContext()
for path in CommandLine.arguments.dropFirst(2) where !path.contains("Testmedien") {
    guard let image = load(path, side: 1000) else { continue }
    for radius in [0.0, 2, 4, 8] {
        let input = CIImage(cgImage: image)
        guard let photo = radius == 0 ? image : context.createCGImage(input.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: input.extent), from: input.extent) else { continue }
        let handler = VNImageRequestHandler(cgImage: photo), search = VNDetectFaceRectanglesRequest()
        prepare(search, cpu: isCPU)
        try? handler.perform([search])
        guard let faces = search.results, !faces.isEmpty else { continue }
        let quality = VNDetectFaceCaptureQualityRequest(), marks = VNDetectFaceLandmarksRequest()
        quality.inputFaceObservations = faces
        marks.inputFaceObservations = faces
        for request in [quality, marks] as [VNRequest] { prepare(request, cpu: isCPU); try? handler.perform([request]) }
        let size = CGSize(width: photo.width, height: photo.height)
        let eyes = (marks.results ?? []).prefix(3).flatMap { [$0.landmarks?.leftEye, $0.landmarks?.rightEye] }.compactMap { $0 }.compactMap { FaceLook.eye(outline: $0.pointsInImage(imageSize: size), pupil: nil)?.opening }
        print("MESSUNG Gesicht \(URL(fileURLWithPath: path).lastPathComponent) Unschärfe \(radius): \(faces.count), Güte \((quality.results ?? []).prefix(3).map { $0.faceCaptureQuality ?? -1 }), Drehung \(faces.prefix(3).map { $0.yaw?.doubleValue ?? 9 }), Augen \(eyes.map { String(format: "%.2f", $0) })")
    }
}
