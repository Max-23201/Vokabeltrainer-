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
    /// Hat das Zeichnen den Hauptfaden aufgehalten, pausiert es bis dahin.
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

    /// Zeichnen darf höchstens ein Viertel der Zeit kosten. Reicht das nicht, sinkt die Auflösung.
    private func watch(cost: Double) {
        guard cost > 0.03 else {
            slowFrames = max(0, slowFrames - 1)
            return
        }
        slowFrames += 2
        // Ein einzelner Aussetzer zählt nicht.
        guard slowFrames >= 6 else { return }
        restUntil = CACurrentMediaTime() + min(1.5, cost * 3)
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
        defer { watch(cost: CACurrentMediaTime() - start) }
        return draw(time: time, patience: .now(), body: body)
    }

    private func draw(time: Double, patience: DispatchTime, body: (DustRenderer.Pass) -> Void) -> Bool {
        guard let renderer, bounds.width > 0, slots.wait(timeout: patience) == .success else { return false }
        guard let drawable = metalLayer.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else {
            slots.signal()
            return false
        }
        commands.addCompletedHandler { [slots] _ in slots.signal() }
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
