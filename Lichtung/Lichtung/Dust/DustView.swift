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

    private var pixelScale: CGFloat { min(3, max(1, traitCollection.displayScale)) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = pixelScale
        metalLayer.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size.height > 0, metalLayer.drawableSize != size { metalLayer.drawableSize = size }
    }

    func render(time: Double, body: (DustRenderer.Pass) -> Void) { draw(time: time, patience: .now(), body: body) }

    private func draw(time: Double, patience: DispatchTime, body: (DustRenderer.Pass) -> Void) {
        guard let renderer, bounds.width > 0, slots.wait(timeout: patience) == .success else { return }
        guard let drawable = metalLayer.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else {
            slots.signal()
            return
        }
        commands.addCompletedHandler { [slots] _ in slots.signal() }
        renderer.encode(into: drawable.texture, commands: commands, size: bounds.size, scale: pixelScale, time: time, body: body)
        commands.present(drawable)
        commands.commit()
        isEmpty = false
        if isHidden { isHidden = false }
    }

    /// Leert die Ebene und blendet sie aus.
    func clear() {
        guard !isEmpty else { return }
        draw(time: 0, patience: .now() + 0.1) { _ in }
        isEmpty = true
        isHidden = true
    }
}
