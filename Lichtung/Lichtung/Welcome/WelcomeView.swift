import UIKit

/// Erster Start: Staub im Licht sammelt sich zu einem kurzen Spruch.
final class WelcomeView: UIView {
    enum Mode { case first, denied, empty }

    var onStart: (() -> Void)?

    private let headline = UILabel()
    private let detail = UILabel()
    private let button = BandButton(title: "LOS", color: Theme.light)
    private var swarm: GrainSwarm?
    private var wake = Wake()
    private var start = 0.0
    private(set) var isRunning = false
    private var mode = Mode.first

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.ink
        clipsToBounds = true
        headline.font = .systemFont(ofSize: 30, weight: .bold)
        detail.font = Theme.text(17, max: 23)
        for label in [headline, detail] {
            label.textColor = Theme.paper
            label.numberOfLines = 0
            addSubview(label)
        }
        detail.alpha = 0.8
        button.accessibilityIdentifier = "los"
        button.addAction(UIAction { [weak self] _ in self?.onStart?() }, for: .touchUpInside)
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var phrase: [(text: String, rect: CGRect)] {
        // Drei kurze Zeilen: In schmalen Buchstaben würde der Staub unleserlich.
        let top = safeAreaInsets.top + 18, height = bounds.height * 0.135, width = bounds.width - 36
        return ["PLATZ", "FÜR", "NEUES"].enumerated().map { ($1, CGRect(x: 18, y: top + CGFloat($0) * (height + 14), width: width, height: height)) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bar = Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom
        button.bounds.size = CGSize(width: bounds.width, height: bar)
        button.center = CGPoint(x: bounds.midX, y: bounds.height - bar / 2)
        let width = min(bounds.width - 36, 440)
        var y = (phrase.last?.rect.maxY ?? 0) + 30
        for (label, space) in [(headline, 10.0), (detail, 0.0)] {
            let size = label.sizeThatFits(CGSize(width: width, height: 500))
            label.bounds.size = CGSize(width: width, height: size.height)
            label.center = CGPoint(x: 18 + width / 2, y: y + size.height / 2)
            y += size.height + space
        }
    }

    func show(_ mode: Mode, renderer: DustRenderer?, now: Double) {
        self.mode = mode
        switch mode {
        case .first:
            headline.text = "Rechts bleibt.\nLinks ist weg."
            detail.text = "Lichtung räumt mit dir deine Fotos auf. Gelöscht wird erst, wenn du es am Ende bestätigst."
            button.title = "LOS"
            button.leading = "Zugriff auf deine Fotos erlauben"
        case .denied:
            headline.text = "Ohne Fotos kein Platz."
            detail.text = "Lichtung darf deine Fotos noch nicht sehen. Erlaube in den Einstellungen unter „Fotos“ den vollen Zugriff."
            button.title = "ÖFFNEN"
            button.leading = "Einstellungen"
        case .empty:
            headline.text = "Hier ist schon Platz."
            detail.text = "Deine Mediathek ist leer. Sobald du Fotos aufnimmst, erscheinen sie hier als Farbschichten."
            button.title = "NEU LADEN"
            button.leading = "Mediathek"
        }
        button.accessibilityLabel = button.leading
        isRunning = true
        start = now
        setNeedsLayout()
        layoutIfNeeded()
        gather(with: renderer)
        for (i, view) in [headline, detail].enumerated() {
            view.alpha = 0
            view.transform = CGAffineTransform(translationX: 0, y: 18)
            UIView.animate(springDuration: 0.9, bounce: 0.1, delay: (swarm == nil ? 0.2 : 1.9) + Double(i) * 0.15) {
                view.alpha = view === self.detail ? 0.8 : 1
                view.transform = .identity
            }
        }
        button.transform = CGAffineTransform(translationX: 0, y: button.bounds.height)
        UIView.animate(springDuration: 0.6, bounce: 0.24, delay: swarm == nil ? 0.4 : 2.3, options: .allowUserInteraction) { self.button.transform = .identity }
    }

    private func gather(with renderer: DustRenderer?) {
        swarm = nil
        guard let renderer, bounds.width > 0 else { return }
        // Warmes Weiß, wie Staub in einem Sonnenstrahl. Nur vereinzelt leuchtet ein Korn in den Farben von WEG und BLEIBT.
        let accents: [SIMD3<Float>] = [SIMD3(1, 0.40, 0.25), SIMD3(1, 0.80, 0.42)]
        let source = GrainSwarm.Source(frame: bounds.insetBy(dx: -40, dy: -40)) { u, v in
            let pick = Double.random(in: 0...1)
            if pick < 0.05 { return accents.randomElement() ?? .one }
            let warm = Float(0.78 + 0.22 * pick)
            return SIMD3(warm, warm * 0.965, warm * 0.86)
        }
        swarm = GrainSwarm.make(renderer: renderer, size: bounds.size, lines: phrase, sources: [source], darkens: false)
    }

    func stop() {
        isRunning = false
        swarm = nil
    }

    func tick(_ beat: Beat, into dust: DustView) {
        guard isRunning else { return }
        wake.step(beat.dt)
        if swarm == nil, let renderer = dust.renderer {
            start = beat.now
            gather(with: renderer)
        }
        guard let swarm else { return }
        let time = Motion.isReduced ? 30 : beat.now - start
        dust.render(time: time) { pass in
            pass.drawLight(right: 0.42 * smooth(time / 2.5), left: 0)
            pass.draw(grains: swarm.buffer, count: swarm.count, time: time, size: swarm.grainSize, gather: 0.7, scatter: 0, fingers: wake.fingers)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { wake.touch(touch.location(in: self), isNew: true) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = touches.first { wake.touch(touch.location(in: self), isNew: false) }
    }
}
