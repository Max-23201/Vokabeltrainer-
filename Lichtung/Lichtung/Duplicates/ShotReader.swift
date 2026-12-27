import Accelerate
import CoreML
import Photos
import UIKit
import Vision

/// Untersucht einzelne Fotos. Nur abseits des Hauptthreads aufrufen: Die Anfragen warten auf das Bild.
/// Alles geschieht auf dem iPhone, nichts wird aus iCloud nachgeladen.
enum ShotReader {
    /// `describes`: ob auch das Motiv beschrieben wird. Das dauert länger.
    static func fingerprint(of asset: PHAsset, describes: Bool) -> Fingerprint? {
        autoreleasepool {
            guard let image = image(of: asset, side: 300, modes: [.fastFormat, .highQualityFormat]),
                  let grid = PixelGrid(image: image, columns: Fingerprint.columns, rows: Fingerprint.rows),
                  var print = Fingerprint(rgba: grid.rgba) else { return nil }
            if describes {
                print.isSketched = true
                if knowsMotifs, let small = upright(image, side: 300) { print.sketch = sketch(of: small) }
            }
            return print
        }
    }

    /// Misst Schärfe und Gesichter. Lässt sich ein Foto nicht öffnen, bleiben die Werte leer.
    static func shot(of asset: PHAsset) -> Shot {
        autoreleasepool {
            guard let image = image(of: asset, side: 1000, modes: [.highQualityFormat, .fastFormat]), let photo = upright(image, side: 1000) else { return Shot() }
            let side = min(640, max(photo.width, photo.height)), looks = faces(in: photo), people = FaceLook.summary(looks)
            return Shot(sharpness: sharpness(of: photo, side: side), side: UInt16(side), faces: UInt8(min(255, people.count)), faceScore: Float(people.score),
                        faceSharpness: people.count > 0 ? faceSharpness(of: photo, looks) : 0)
        }
    }

    // MARK: Bilder

    private static func image(of asset: PHAsset, side: CGFloat, modes: [PHImageRequestOptionsDeliveryMode]) -> UIImage? {
        let shape = Double(max(1, asset.pixelWidth)) / Double(max(1, asset.pixelHeight))
        for mode in modes {
            let options = PHImageRequestOptions()
            options.isSynchronous = true
            options.deliveryMode = mode
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            var result: UIImage?
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: options) { image, _ in result = image }
            // Manche Vorschaubilder sind quadratisch beschnitten. Damit ließe sich nichts vergleichen.
            if let result, result.size.height > 0, abs(Double(result.size.width / result.size.height) / shape - 1) < 0.06 { return result }
        }
        return PixelGrid.thumbnail(of: asset)
    }

    /// Dreht ein Bild richtig herum und verkleinert es auf höchstens `side` Punkte Kantenlänge.
    static func upright(_ image: UIImage, side: Int) -> CGImage? {
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale), longest = max(size.width, size.height)
        guard longest >= 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1, CGFloat(side) / longest)
        let width = max(1, Int((size.width * scale).rounded())), height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        UIGraphicsPopContext()
        return context.makeImage()
    }

    // MARK: Schärfe

    /// Stärke feiner Kanten: Ein verwackeltes oder unscharfes Foto hat kaum welche.
    static func sharpness(of image: CGImage, side: Int) -> Float {
        let scale = Double(side) / Double(max(image.width, image.height))
        // Die Faltung braucht mindestens drei Zeilen und eine gerade Zahl von Spalten.
        let width = max(4, Int((Double(image.width) * scale).rounded()) / 2 * 2), height = max(3, Int((Double(image.height) * scale).rounded()))
        var gray = [UInt8](repeating: 0, count: width * height)
        let isDrawn = gray.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return 0 }
        let plane = vDSP.integerToFloatingPoint(gray, floatingPointType: Float.self)
        let kernel: [Float] = [0, 1, 0, 1, -4, 1, 0, 1, 0]
        let edges = vDSP.convolve(plane, rowCount: height, columnCount: width, with3x3Kernel: kernel)
        let strength = vDSP.rootMeanSquare(edges)
        return strength.isFinite ? strength : 0
    }

    /// Schärfe der größten Gesichter, nach ihrer Größe gewichtet
    static func faceSharpness(of image: CGImage, _ looks: [FaceLook]) -> Float {
        var sum = 0.0, weight = 0.0
        for look in looks.prefix(4) where look.area > (looks.first?.area ?? 0) * 0.2 {
            let frame = CGRect(x: look.frame.minX * CGFloat(image.width), y: (1 - look.frame.maxY) * CGFloat(image.height),
                               width: look.frame.width * CGFloat(image.width), height: look.frame.height * CGFloat(image.height)).integral
            guard frame.width >= 12, frame.height >= 12, let face = image.cropping(to: frame) else { continue }
            // Immer dieselbe Größe: Sonst wirkte ein kleineres Gesicht schärfer.
            sum += Double(sharpness(of: face, side: 128)) * look.area
            weight += look.area
        }
        return weight > 0 ? Float(sum / weight) : 0
    }

    // MARK: Motiv

    /// Ob iOS Motive wirklich unterscheidet. Im Simulator beschreibt es alle Bilder gleich: Dann gälte alles als doppelt.
    private static let knowsMotifs: Bool = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let frame = CGRect(x: 0, y: 0, width: 300, height: 300), renderer = UIGraphicsImageRenderer(size: frame.size, format: format)
        let board = renderer.image { context in
            UIColor.white.setFill()
            context.fill(frame)
            UIColor.black.setFill()
            for i in 0..<100 where (i + i / 10) % 2 == 0 { context.fill(CGRect(x: i % 10 * 30, y: i / 10 * 30, width: 30, height: 30)) }
        }
        let evening = renderer.image { context in
            UIColor.systemOrange.setFill()
            context.fill(frame)
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 190, width: 300, height: 110))
            UIColor.systemYellow.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 90, y: 90, width: 120, height: 120))
        }
        guard let a = board.cgImage, let b = evening.cgImage, let distance = Fingerprint.distance(sketch(of: a), sketch(of: b)) else { return false }
        return distance > 0.25
    }()

    static func sketch(of image: CGImage) -> [Int8] {
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        request.imageCropAndScaleOption = .scaleFill
        prepare(request)
        try? VNImageRequestHandler(cgImage: image).perform([request])
        guard let result = request.results?.first, result.elementType == .float, result.elementCount > 0 else { return [] }
        var values = [Float](repeating: 0, count: result.elementCount)
        _ = values.withUnsafeMutableBytes { result.data.copyBytes(to: $0) }
        return Fingerprint.sketch(of: values)
    }

    /// Der Simulator hat keinen Zugriff auf die Neural Engine und rechnet auf dem Prozessor.
    private static func prepare(_ request: VNRequest) {
        #if targetEnvironment(simulator)
        for device in MLComputeDevice.allComputeDevices {
            if case .cpu = device { request.setComputeDevice(device, for: .main) }
        }
        #endif
    }

    // MARK: Gesichter

    static func faces(in image: CGImage) -> [FaceLook] {
        let handler = VNImageRequestHandler(cgImage: image), search = VNDetectFaceRectanglesRequest()
        prepare(search)
        try? handler.perform([search])
        let faces = (search.results ?? []).sorted { area(of: $0) > area(of: $1) }.prefix(12)
        guard !faces.isEmpty else { return [] }

        let quality = VNDetectFaceCaptureQualityRequest(), marks = VNDetectFaceLandmarksRequest()
        quality.inputFaceObservations = Array(faces)
        marks.inputFaceObservations = Array(faces)
        for request in [quality, marks] as [VNRequest] {
            prepare(request)
            // Fällt eines der Verfahren aus, zählt das andere.
            try? handler.perform([request])
        }
        let size = CGSize(width: image.width, height: image.height)
        return faces.map { face in
            var look = FaceLook()
            look.area = area(of: face)
            look.frame = face.boundingBox
            look.yaw = face.yaw?.doubleValue ?? 0
            look.pitch = face.pitch?.doubleValue ?? 0
            if let value = nearest(to: face, in: quality.results)?.faceCaptureQuality { look.quality = Double(value) }
            if let landmarks = nearest(to: face, in: marks.results)?.landmarks {
                let eyes = [(landmarks.leftEye, landmarks.leftPupil), (landmarks.rightEye, landmarks.rightPupil)].compactMap { eye, pupil in
                    eye.flatMap { FaceLook.eye(outline: $0.pointsInImage(imageSize: size), pupil: pupil?.pointsInImage(imageSize: size).first) }
                }
                if !eyes.isEmpty {
                    look.eyeOpening = eyes.map(\.opening).reduce(0, +) / Double(eyes.count)
                    let gazes = eyes.compactMap(\.gaze)
                    if !gazes.isEmpty { look.gaze = gazes.reduce(0, +) / Double(gazes.count) }
                }
            }
            return look
        }
    }

    private static func area(of face: VNFaceObservation) -> Double { Double(face.boundingBox.width * face.boundingBox.height) }

    private static func nearest(to face: VNFaceObservation, in others: [VNFaceObservation]?) -> VNFaceObservation? {
        func distance(_ other: VNFaceObservation) -> CGFloat {
            hypot(other.boundingBox.midX - face.boundingBox.midX, other.boundingBox.midY - face.boundingBox.midY)
        }
        guard let best = others?.min(by: { distance($0) < distance($1) }), distance(best) < face.boundingBox.width * 0.4 else { return nil }
        return best
    }
}
