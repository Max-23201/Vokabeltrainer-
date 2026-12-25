import Metal
import QuartzCore
import UIKit

/// Durchsichtige Metal-Ebene, die über allen Bildschirmen liegt. Berührungen gehen durch sie hindurch.
final class DustView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    var renderer: DustRenderer? {
        didSet {
            metalLayer.device = renderer?.device
            setNeedsLayout()
        }
    }

    private var isEmpty = true
    /// Höchstens zwei Bilder gleichzeitig in Arbeit. Kommt die Grafik nicht nach, fällt ein Bild aus und die Oberfläche bleibt bedienbar.
    private let slots = DispatchSemaphore(value: 2)
    /// Dauern die Bilder zu lange, pausiert das Zeichnen bis dahin.
    private var restUntil = 0.0
    private var slowFrames = 0
    private var detail: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = nil
        metalLayer.isOpaque = false
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var pixelScale: CGFloat { max(1, min(3, traitCollection.displayScale) * detail) }

    /// Ein Bild hat so lange gedauert, dass die Bedienung leiden würde: Das Zeichnen macht Pausen, danach sinkt die Auflösung.
    private func slowDown(_ duration: Double) {
        slowFrames += 2
        // Ein einzelner Aussetzer zählt nicht.
        guard slowFrames >= 6 else { return }
        restUntil = CACurrentMediaTime() + min(1.5, duration * 3)
        if slowFrames >= 14, pixelScale > 1 {
            slowFrames = 0
            detail *= 0.66
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = pixelScale
        metalLayer.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size.height > 0, metalLayer.drawableSize != size { metalLayer.drawableSize = size }
    }

    /// Liefert `false`, wenn das Bild ausgefallen ist.
    @discardableResult
    func render(time: Double, body: (DustRenderer.Pass) -> Void) -> Bool {
        let start = CACurrentMediaTime()
        guard start >= restUntil else { return false }
        let isDrawn = draw(time: time, patience: .now(), body: body)
        let duration = CACurrentMediaTime() - start
        if duration > 0.03 { slowDown(duration) } else if isDrawn { slowFrames = max(0, slowFrames - 1) }
        return isDrawn
    }

    private func draw(time: Double, patience: DispatchTime, body: (DustRenderer.Pass) -> Void) -> Bool {
        guard let renderer, bounds.width > 0, slots.wait(timeout: patience) == .success else { return false }
        guard let drawable = metalLayer.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else {
            slots.signal()
            return false
        }
        let start = CACurrentMediaTime()
        commands.addCompletedHandler { [slots, weak self] _ in
            slots.signal()
            let duration = CACurrentMediaTime() - start
            if duration > 0.06 { DispatchQueue.main.async { self?.slowDown(duration) } }
        }
        renderer.encode(into: drawable.texture, commands: commands, size: bounds.size, scale: pixelScale, time: time, body: body)
        commands.present(drawable)
        commands.commit()
        isEmpty = false
        if isHidden { isHidden = false }
        return true
    }

    /// Leert die Ebene und blendet sie aus.
    func clear() {
        guard !isEmpty else { return }
        _ = draw(time: 0, patience: .now() + 0.1) { _ in }
        isEmpty = true
        isHidden = true
    }
}
