import UIKit

/// Finale: Aus dem Staub der gelöschten Fotos wird die Zahl des gewonnenen Platzes. Der Raum wird hell.
final class FinaleView: UIView {
    var onContinue: (() -> Void)?

    private let haptics: Haptics
    private let dawn = CAGradientLayer()
    private let staticNumber = CAShapeLayer()
    private let headline = UILabel()
    private let detail = UILabel()
    private let hint = UILabel()
    private let button = BandButton(title: "WEITER", color: Theme.light)
    private var swarm: GrainSwarm?
    private var wake = Wake()
    private var start = 0.0
    private var leaveStart: Double?
    private var isBright = false
    private(set) var isRunning = false

    init(haptics: Haptics) {
        self.haptics = haptics
        super.init(frame: .zero)
        backgroundColor = Theme.ink
        clipsToBounds = true
        dawn.type = .radial
        dawn.colors = [Theme.paper.cgColor, Theme.paper.cgColor, UIColor(red: 1, green: 0.965, blue: 0.82, alpha: 1).cgColor, Theme.light.withAlphaComponent(0).cgColor]
        dawn.locations = [0, 0.45, 0.75, 1]
        layer.addSublayer(dawn)
        staticNumber.fillColor = Theme.ink.cgColor
        layer.addSublayer(staticNumber)

        headline.text = "leichter."
        headline.font = .systemFont(ofSize: 44, weight: .bold)
        detail.font = Theme.text(17, max: 22)
        hint.font = Theme.text(14, max: 18)
        hint.alpha = 0.66
        for label in [headline, detail, hint] {
            label.textColor = Theme.ink
            label.numberOfLines = 0
            addSubview(label)
        }
        headline.accessibilityIdentifier = "leichter"
        button.accessibilityIdentifier = "weiter"
        button.addAction(UIAction { [weak self] _ in self?.onContinue?() }, for: .touchUpInside)
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var texts = (value: "0", unit: "MB")

    /// Rechtecke für Zahl und Einheit
    private var numberLines: [(text: String, rect: CGRect)] {
        let height = bounds.height, y = safeAreaInsets.top + height * 0.075, tall = height * 0.27, low = height * 0.125
        // Ein Komma ragt nach unten und braucht Platz.
        let gap = texts.value.contains(",") ? tall * 0.215 : 12
        let width = bounds.width - 36
        return [(texts.value, CGRect(x: 18, y: y, width: width, height: tall)), (texts.unit, CGRect(x: 18, y: y + tall + gap, width: width, height: low))]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bar = Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom
        button.bounds.size = CGSize(width: bounds.width, height: bar)
        button.center = CGPoint(x: bounds.midX, y: bounds.height - bar / 2)
        let width = min(bounds.width - 32, 440)
        var y = numberLines[1].rect.maxY + 22
        for (label, space) in [(headline, 12.0), (detail, 10.0), (hint, 0.0)] {
            let size = label.sizeThatFits(CGSize(width: width, height: 400))
            label.bounds.size = CGSize(width: width, height: size.height)
            label.center = CGPoint(x: 16 + width / 2, y: y + size.height / 2)
            y += size.height + space
        }
    }

    struct Tile {
        var item: PhotoItem
        var frame: CGRect
    }

    func show(deleted: [PhotoItem], tiles: [Tile], grids: [PhotoItem: PixelGrid], ledger: Ledger, renderer: DustRenderer?, now: Double) {
        texts = Format.sizeParts(deleted.totalBytes)
        let count = Format.count(deleted)
        let total = ledger.state
        if total.freedCount > deleted.count {
            detail.text = "\(count) losgelassen. Insgesamt sind es jetzt \(Format.integer(total.freedCount)) mit \(Format.size(total.freedBytes))."
        } else {
            detail.text = Motion.isReduced ? "\(count) losgelassen." : "\(count) losgelassen. Fahr mit dem Finger durch die Zahl."
        }
        hint.text = "Der Platz wird frei, sobald du in Fotos das Album „Zuletzt gelöscht“ leerst. Bis dahin kannst du 30 Tage lang alles zurückholen."
        setNeedsLayout()
        layoutIfNeeded()

        start = now
        leaveStart = nil
        isBright = false
        isRunning = true
        wake = Wake()
        swarm = nil
        CATransaction.immediately {
            staticNumber.path = nil
            backgroundColor = Theme.ink
            dawn.isHidden = false
            dawn.frame = bounds
        }

        let lines = numberLines, size = bounds.size
        if let renderer, !Motion.isReduced {
            let sources = tiles.map { tile -> GrainSwarm.Source in
                let grid = grids[tile.item]
                return GrainSwarm.Source(frame: tile.frame) { u, v in grid?.color(u, v) ?? SIMD3(0.5, 0.48, 0.46) }
            }
            swarm = GrainSwarm.make(renderer: renderer, size: size, lines: lines, sources: sources, darkens: true)
        }
        if swarm == nil {
            let path = CGMutablePath()
            for line in lines { StretchType.shared.add(line.text, in: line.rect, to: path) }
            CATransaction.immediately { staticNumber.path = path }
        }

        let quick = swarm == nil
        let labels = [headline, detail, hint]
        for label in labels {
            label.layer.removeAllAnimations()
            label.alpha = 0
            label.transform = CGAffineTransform(translationX: 0, y: 18)
        }
        button.transform = CGAffineTransform(translationX: 0, y: button.bounds.height)
        for (i, label) in labels.enumerated() {
            UIView.animate(springDuration: 0.8, bounce: 0.1, delay: (quick ? 0.2 : 2.45) + Double(i) * 0.12) {
                label.alpha = label === self.hint ? 0.66 : 1
                label.transform = .identity
            }
        }
        UIView.animate(springDuration: 0.6, bounce: 0.24, delay: quick ? 0.4 : 3.0, options: .allowUserInteraction) { self.button.transform = .identity }
        haptics.gather()
        UIAccessibility.post(notification: .screenChanged, argument: headline)
        headline.accessibilityLabel = "\(texts.value) \(texts.unit) leichter"
    }

    /// Der Wind nimmt die Körner mit, dann ist Platz für die Übersicht.
    func leave(now: Double, completion: @escaping () -> Void) {
        guard leaveStart == nil else { return }
        leaveStart = now
        UIView.animate(withDuration: 0.3) {
            for label in [self.headline, self.detail, self.hint] { label.alpha = 0 }
            self.staticNumber.opacity = 0
        }
        UIView.animate(springDuration: 0.45, bounce: 0) { self.button.transform = CGAffineTransform(translationX: 0, y: self.button.bounds.height) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (swarm == nil ? 0.35 : 0.75)) { completion() }
    }

    func stop() {
        isRunning = false
        swarm = nil
        staticNumber.opacity = 1
    }

    func tick(_ beat: Beat, into dust: DustView) {
        guard isRunning else { return }
        let time = beat.now - start
        if !isBright {
            let g = Motion.isReduced ? 1 : smooth((time - 0.25) / 1.5)
            let radius = hypot(bounds.width, bounds.height) * 1.15 * g * g
            CATransaction.immediately {
                dawn.startPoint = CGPoint(x: 0.5, y: 0.36)
                dawn.endPoint = CGPoint(x: 0.5 + max(0.001, radius / bounds.width), y: 0.36 + max(0.001, radius / bounds.height))
                if g >= 1 {
                    isBright = true
                    backgroundColor = Theme.paper
                    dawn.isHidden = true
                }
            }
        }
        wake.step(beat.dt)
        guard let swarm else { return dust.clear() }
        dust.render(time: time) { pass in
            let scatter = leaveStart.map { clamp((beat.now - $0) / 0.7) } ?? 0
            pass.draw(grains: swarm.buffer, count: swarm.count, time: time, size: swarm.grainSize, gather: 1.15, scatter: scatter, fingers: wake.fingers)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { wake.touch(touch.location(in: self), isNew: true) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { wake.touch(touch.location(in: self), isNew: false) }
    }
}
