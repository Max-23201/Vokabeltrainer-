import CoreImage
import ImageIO
import Photos
import UIKit

/// Stark verkleinertes Foto als Farbraster
struct PixelGrid: Sendable {
    let columns: Int
    let rows: Int
    /// RGBA, zeilenweise von oben links
    let rgba: [UInt8]

    init?(image: UIImage, columns: Int, rows: Int) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.translateBy(x: 0, y: CGFloat(rows))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        image.draw(in: CGRect(x: 0, y: 0, width: columns, height: rows))
        UIGraphicsPopContext()
        guard let data = context.data else { return nil }
        let pointer = data.bindMemory(to: UInt8.self, capacity: columns * rows * 4)
        self.columns = columns
        self.rows = rows
        rgba = Array(UnsafeBufferPointer(start: pointer, count: columns * rows * 4))
    }

    /// Nur abseits des Hauptthreads aufrufen: Die Anfrage wartet auf das Bild.
    static func load(_ asset: PHAsset, columns: Int, rows: Int) -> PixelGrid? {
        autoreleasepool {
            let size = CGSize(width: columns * 3, height: rows * 3)
            // Meist liegt ein kleines Vorschaubild bereit. Sonst verkleinert iOS die Aufnahme, zuletzt hilft die Datei selbst.
            let image = preview(of: asset, size: size, mode: .fastFormat) ?? preview(of: asset, size: size, mode: .highQualityFormat) ?? thumbnail(of: asset)
            return image.flatMap { PixelGrid(image: $0, columns: columns, rows: rows) }
        }
    }

    private static func preview(of asset: PHAsset, size: CGSize, mode: PHImageRequestOptionsDeliveryMode) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = mode
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var result: UIImage?
        PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, _ in result = image }
        return result
    }

    private static func thumbnail(of asset: PHAsset) -> UIImage? {
        // Riesige Panoramen und Rohdaten nicht eigens laden: Hier geht es nur um ein paar Farben.
        guard asset.mediaType == .image, asset.pixelWidth * asset.pixelHeight < 30_000_000 else { return nil }
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        var file: Data?
        PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in file = data }
        guard let file, let source = CGImageSourceCreateWithData(file as CFData, nil) else { return nil }
        let settings: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 160,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// Farbe an einer Stelle (0 bis 1)
    func color(_ u: Double, _ v: Double) -> SIMD3<Float> {
        let x = min(columns - 1, max(0, Int(u * Double(columns)))), y = min(rows - 1, max(0, Int(v * Double(rows))))
        let i = (y * columns + x) * 4
        return SIMD3(Float(rgba[i]), Float(rgba[i + 1]), Float(rgba[i + 2])) / 255
    }

    private static let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])

    /// Weich gezeichnete Fassung als Umgebungslicht der Bühne
    func glow() -> UIImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(rgba) as CFData),
              let small = CGImage(width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        let size = CGRect(x: 0, y: 0, width: 108, height: 234)
        let image = CIImage(cgImage: small)
            .transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(columns), y: size.height / CGFloat(rows)))
            .clampedToExtent()
            .applyingGaussianBlur(sigma: 13)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.5])
            .cropped(to: size)
        guard let result = Self.context.createCGImage(image, from: size) else { return nil }
        return UIImage(cgImage: result)
    }
}
