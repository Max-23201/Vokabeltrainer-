import CoreImage
import Metal
import UIKit

/// Kurze Einführung zum Mitmachen: einmal nach links, einmal nach rechts, dann ein Satz zu den Doppelten.
/// Geübt wird mit gezeichneten Bildern. An der Mediathek ändert sich nichts.
final class TutorialView: UIView {
    var onFinish: (() -> Void)?

    private enum Step: Int { case left, right, duplicates }

    private let haptics: Haptics
    private let headline = UILabel()
    private let detail = UILabel()
    private let skipButton = UIButton(type: .system)
    private let marks = (0..<3).map { _ in UIView() }
    private let seesaw = SeesawBar()
    private let button = BandButton(title: "VERSTANDEN", color: Theme.light)
    /// Ersatz, falls kein Metal zur Verfügung steht
    private let plain = UIImageView()

    private var step = Step.left
    private var renderer: DustRenderer?
    private var textures: [Int: MTLTexture] = [:]
    private var images: [UIImage] = []

    private var card = PhotoCard(PhotoItem(id: "einfuehrung", date: .distantPast, width: 3, height: 4, bytes: 0))
    private var entrance = Spring(0, stiffness: 130, damping: 16)
    private var balance = Spring(0, stiffness: 260, damping: 19)
    private var lightRight = Spring(0, stiffness: 90, damping: 13)
    private var lightLeft = Spring(0, stiffness: 90, damping: 14)
    private var drag: (touch: UITouch, start: CGPoint, samples: [(time: Double, x: Double)])?
    private var start = 0.0
    private var stepStart = 0.0
    private var nextStepAt: Double?
    private var hintAt = 0.0
    private(set) var isRunning = false

    init(haptics: Haptics) {
        self.haptics = haptics
        super.init(frame: .zero)
        backgroundColor = Theme.ink
        clipsToBounds = true
        plain.contentMode = .scaleAspectFill
        plain.clipsToBounds = true
        plain.layer.cornerRadius = 26
        addSubview(plain)
        headline.font = .systemFont(ofSize: 32, weight: .bold)
        headline.adjustsFontSizeToFitWidth = true
        headline.minimumScaleFactor = 0.7
        headline.numberOfLines = 2
        detail.font = Theme.text(17, max: 22)
        detail.numberOfLines = 0
        for label in [headline, detail] {
            label.textColor = Theme.paper
            addSubview(label)
        }
        headline.accessibilityIdentifier = "einfuehrung-titel"
        for mark in marks {
            mark.layer.cornerRadius = 2.5
            addSubview(mark)
        }
        var style = UIButton.Configuration.plain()
        style.baseForegroundColor = Theme.paper
        style.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 4)
        style.attributedTitle = AttributedString("Überspringen", attributes: AttributeContainer([.font: Theme.text(16, .semibold, max: 20)]))
        skipButton.configuration = style
        skipButton.accessibilityIdentifier = "ueberspringen"
        skipButton.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        addSubview(skipButton)
        seesaw.setInfo(gone: "Links", stay: "Rechts")
        seesaw.onTap = { [weak self] direction in self?.tapped(direction) }
        addSubview(seesaw)
        button.leading = "Los geht’s"
        button.accessibilityIdentifier = "verstanden"
        button.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Aufbau

    private var barHeight: CGFloat { Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = safeAreaInsets.top + 8, margin: CGFloat = 18, width = bounds.width - 2 * margin
        let skip = skipButton.sizeThatFits(CGSize(width: width, height: 44))
        skipButton.frame = CGRect(x: bounds.width - margin - skip.width + 4, y: top, width: skip.width, height: 44)
        for (i, mark) in marks.enumerated() { mark.frame = CGRect(x: margin + CGFloat(i) * 32, y: top + 20, width: 26, height: 5) }
        let title = headline.sizeThatFits(CGSize(width: width, height: 90))
        headline.bounds.size = CGSize(width: width, height: min(90, title.height))
        headline.center = CGPoint(x: bounds.midX, y: top + 62 + headline.bounds.height / 2)
        let text = detail.sizeThatFits(CGSize(width: min(width, 440), height: 200))
        detail.bounds.size = CGSize(width: min(width, 440), height: text.height)
        detail.center = CGPoint(x: margin + detail.bounds.width / 2, y: top + 62 + headline.bounds.height + 8 + text.height / 2)
        for view in [seesaw, button] {
            view.bounds.size = CGSize(width: bounds.width, height: barHeight)
            view.center = CGPoint(x: bounds.midX, y: bounds.height - barHeight / 2)
        }
        shownBalance = .nan
        updateBar()
    }

    private var shownBalance = Double.nan

    private func updateBar() {
        guard shownBalance != balance.value else { return }
        shownBalance = balance.value
        seesaw.update(balance: balance.value)
    }

    /// Lage der Übungskarte
    private var place: CGRect {
        let top = detail.frame.maxY + 26, bottom = bounds.height - barHeight - 24, room = max(120, bottom - top)
        let height = min(room, (bounds.width - 76) * 4 / 3), width = height * 3 / 4
        return CGRect(x: bounds.midX - width / 2, y: top + (room - height) / 2, width: width, height: height)
    }

    /// 0 = verwackelt, 1 = gelungen
    private static func draw() -> [UIImage] {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 900, height: 1200)
        func scene(_ size: CGSize, _ prepare: (CGContext) -> Void) -> UIImage {
            UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor.black.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                context.cgContext.scaleBy(x: size.width / 21, y: size.height / 28)
                prepare(context.cgContext)
            }
        }
        let good = scene(size) { ModePicture.landscape(CGRect(x: 0, y: 0, width: 21, height: 28), in: $0) }
        // Verwackelt: schief gehalten und die Kamera bewegt
        let tilted = scene(CGSize(width: 450, height: 600)) { context in
            Swatch(l: 0.80, c: 0.075, h: 232).uiColor.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 21, height: 28))
            context.translateBy(x: 10.5, y: 14)
            context.rotate(by: -0.2)
            context.translateBy(x: -10.5, y: -14)
            ModePicture.landscape(CGRect(x: -4, y: -2, width: 27, height: 31), in: context)
        }
        guard let sharp = CIImage(image: tilted) else { return [good, good] }
        let shaken = sharp.clampedToExtent()
            .applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: 34, kCIInputAngleKey: 0.6])
            .applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: -0.10, kCIInputSaturationKey: 0.8])
        guard let picture = CIContext().createCGImage(shaken, from: sharp.extent) else { return [good, good] }
        return [UIImage(cgImage: picture), good]
    }

    // MARK: Ablauf

    func start(renderer: DustRenderer?, now: Double) {
        self.renderer = renderer
        if images.isEmpty { images = Self.draw() }
        textures = [:]
        if let renderer { for (i, image) in images.enumerated() { textures[i] = renderer.makeTexture(from: image) } }
        haptics.prepare()
        start = now
        isRunning = true
        drag = nil
        balance.snap(to: 0)
        lightLeft.snap(to: 0)
        lightRight.snap(to: 0)
        button.transform = CGAffineTransform(translationX: 0, y: barHeight)
        seesaw.transform = CGAffineTransform(translationX: 0, y: barHeight)
        UIView.animate(springDuration: 0.6, bounce: 0.2, delay: 0.15, options: .allowUserInteraction) { self.seesaw.transform = .identity }
        begin(.left, now: now)
    }

    func stop() {
        isRunning = false
        textures = [:]
        plain.image = nil
        haptics.sand(0)
    }

    private func begin(_ step: Step, now: Double) {
        self.step = step
        stepStart = now
        nextStepAt = nil
        hintAt = now + 1.1
        card = PhotoCard(card.item)
        entrance.snap(to: 0)
        entrance.target = 1
        switch step {
        case .left:
            headline.text = "Links ist weg."
            detail.text = "Wisch das Bild nach links."
        case .right:
            headline.text = "Rechts bleibt."
            detail.text = "Dieses ist gelungen. Wisch es nach rechts."
        case .duplicates:
            headline.text = "Doppelte findet Lichtung."
            detail.text = "Oben rechts unter „Doppelte“ siehst du ähnliche Fotos. Das beste ist schon ausgesucht. Gelöscht wird immer erst, wenn du es bestätigst."
            UIView.animate(springDuration: 0.55, bounce: 0.2, options: .allowUserInteraction) {
                self.seesaw.transform = CGAffineTransform(translationX: 0, y: self.barHeight)
                self.button.transform = .identity
            }
        }
        for (i, mark) in marks.enumerated() {
            UIView.animate(withDuration: 0.3) { mark.backgroundColor = Theme.paper.withAlphaComponent(i <= step.rawValue ? 1 : 0.28) }
        }
        setNeedsLayout()
        layoutIfNeeded()
        for (i, label) in [headline, detail].enumerated() {
            label.alpha = 0
            label.transform = CGAffineTransform(translationX: Motion.isReduced ? 0 : 26, y: 0)
            UIView.animate(springDuration: 0.5, bounce: 0.12, delay: Double(i) * 0.06) {
                label.alpha = label === self.detail ? 0.82 : 1
                label.transform = .identity
            }
        }
        UIAccessibility.post(notification: .layoutChanged, argument: headline)
    }

    private func finish() {
        guard isRunning else { return }
        haptics.tap()
        onFinish?()
    }

    /// Richtung, die in diesem Schritt geübt wird
    private var wanted: Int { step == .left ? -1 : 1 }

    private func decide(speed: Double, now: Double) {
        guard card.decision == 0 else { return }
        card.decision = wanted
        card.decidedAt = now
        card.speed = speed
        card.nudge = nil
        balance.target = Double(wanted) * 1.2
        if wanted > 0 {
            haptics.stay()
            lightRight.velocity += 5.5
            card.x.tune(stiffness: 60, damping: 13)
            card.x.target = Double(bounds.width) * 1.5
            card.x.velocity = max(speed, 700)
        } else {
            haptics.crumble()
            lightLeft.velocity += 3
        }
        nextStepAt = now + (wanted > 0 ? 0.6 : 0.95)
    }

    private func tapped(_ direction: Int) {
        guard isRunning, step != .duplicates, drag == nil, card.decision == 0, direction == wanted else { return }
        decide(speed: Double(direction) * 500, now: CACurrentMediaTime())
    }

    // MARK: Berührung

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isRunning, step != .duplicates, drag == nil, card.decision == 0, let touch = touches.first else { return }
        let point = touch.location(in: self)
        guard point.y > detail.frame.maxY, point.y < bounds.height - barHeight else { return }
        hintAt = .infinity
        card.grip = point.y > place.midY + place.height * 0.18 ? -1 : 1
        drag = (touch, CGPoint(x: point.x - card.x.value, y: point.y - card.y.value), [(touch.timestamp, point.x)])
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let current = drag, touches.contains(current.touch) else { return }
        let point = current.touch.location(in: self)
        card.x.snap(to: Double(point.x - current.start.x))
        card.y.snap(to: Double(point.y - current.start.y) * 0.55)
        drag?.samples.append((current.touch.timestamp, point.x))
        if current.samples.count > 5 { drag?.samples.removeFirst() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches, cancelled: true) }

    private func release(_ touches: Set<UITouch>, cancelled: Bool) {
        guard let current = drag, touches.contains(current.touch), let first = current.samples.first, let last = current.samples.last else { return }
        drag = nil
        haptics.sand(0)
        let speed = (last.x - first.x) / max(0.008, last.time - first.time), pull = card.x.value * Double(wanted)
        if !cancelled, pull > Double(bounds.width) * 0.24 || (speed * Double(wanted) > 480 && pull > 16) {
            return decide(speed: speed, now: CACurrentMediaTime())
        }
        card.x.tune(stiffness: 230, damping: 21)
        card.x.target = 0
        card.x.velocity = speed * 0.4
        card.y.target = 0
        balance.target = 0
        hintAt = CACurrentMediaTime() + 1.2
    }

    // MARK: Takt

    func tick(_ beat: Beat, into dust: DustView) {
        guard isRunning else { return }
        let now = beat.now, dt = beat.dt, width = Double(bounds.width)
        if let next = nextStepAt, now >= next, let following = Step(rawValue: step.rawValue + 1) {
            balance.target = 0
            begin(following, now: now)
        }
        entrance.step(dt)
        card.x.step(dt)
        card.y.step(dt)

        // Rührt sich nichts, zeigt die Karte selbst, wohin es geht.
        if step != .duplicates, drag == nil, card.decision == 0, now >= hintAt, !Motion.isReduced {
            let q = (now - hintAt) / 1.2
            if q < 1 {
                card.x.snap(to: Double(wanted) * 0.24 * width * pow(sin(q * .pi), 1.4))
            } else {
                card.x.snap(to: 0)
                hintAt = now + 1.3
            }
        }
        if card.decision == 0 {
            let d = card.x.value / (width * 0.32)
            card.dust = Motion.isReduced ? 0 : PhotoCard.dust(forPull: d)
            balance.value = mix(balance.value, clamp(d, -1, 1), 1 - exp(-dt * 20))
            balance.target = balance.value
            balance.velocity = 0
            lightRight.target = clamp(d)
            lightLeft.target = clamp(-d)
            if drag != nil { haptics.sand(card.dust * 2) }
        } else {
            let age = now - card.decidedAt
            lightRight.target = 0
            lightLeft.target = 0
            if card.decision < 0 {
                card.speed *= exp(-dt * 7)
                card.x.value += clamp(card.speed, -900, 0) * dt * 0.35
                card.dust = min(1, card.dust + dt * (0.62 + 0.5 * age))
            }
        }
        balance.step(dt)
        lightRight.step(dt)
        lightLeft.step(dt)
        lightRight.value = max(0, lightRight.value)
        lightLeft.value = max(0, lightLeft.value)
        CATransaction.immediately { updateBar() }
        if dust.renderer == nil || textures.count < images.count { drawPlain(now) } else { draw(now, into: dust) }
    }

    private func draw(_ now: Double, into dust: DustView) {
        plain.image = nil
        let frame = place, width = Double(bounds.width), height = Double(bounds.height), e = 1 - entrance.value
        dust.render(time: now - start) { pass in
            pass.drawLight(right: max(0, lightRight.value) * 0.95, left: max(0, lightLeft.value))
            var look = DustRenderer.Card()
            look.center = CGPoint(x: Double(frame.midX), y: Double(frame.midY) + e * height * 0.42)
            look.size = frame.size
            look.alpha = smooth(entrance.value * 2.2)
            guard step == .duplicates else {
                let d = card.x.value / width
                look.offset = CGPoint(x: card.x.value, y: card.y.value)
                look.rotation = SIMD3(-card.y.value / height * 0.5 - e * 0.5, d * 0.5, d * 0.24 * card.grip - e * 0.10)
                look.scale = 1 - 0.18 * e
                look.progress = card.dust
                look.seed = card.seed
                look.light = clamp(d * 3.1)
                look.gloss = 1.35 - d * 2.1
                if Motion.isReduced, card.decision < 0 { look.alpha *= 1 - clamp((now - card.decidedAt) / 0.3) }
                return pass.draw(look, texture: textures[step == .left ? 0 : 1])
            }
            // Drei ähnliche Bilder. Die beiden hinteren zerfallen, das beste rückt in die Mitte.
            let gone = clamp((now - stepStart - 1.5) / 1.1), settle = smooth(gone * 1.4)
            for (i, side) in [(1, 1.0), (2, -1.0)] {
                var twin = look
                twin.scale = 0.72
                twin.offset = CGPoint(x: side * width * 0.17 * smooth(entrance.value), y: -10)
                twin.rotation = SIMD3(0, 0, side * 0.16)
                twin.progress = Motion.isReduced ? 0 : gone * (i == 1 ? 1 : clamp(gone * 1.15))
                if Motion.isReduced { twin.alpha *= 1 - gone }
                twin.seed = Double(i) * 7
                twin.brightness = 0.8
                if gone < 1 { pass.draw(twin, texture: textures[0]) }
            }
            look.scale = mix(0.74, 0.88, settle) * (1 - 0.18 * e)
            look.offset = CGPoint(x: 0, y: mix(10, 0, settle))
            look.light = 0.35 * settle
            pass.draw(look, texture: textures[1])
        }
    }

    private func drawPlain(_ now: Double) {
        let image = images[step == .left ? 0 : 1]
        if plain.image !== image { plain.image = image }
        plain.transform = .identity
        plain.frame = place
        plain.transform = CGAffineTransform(translationX: card.x.value, y: card.y.value).rotated(by: card.x.value / Double(bounds.width) * 0.24)
        plain.alpha = card.decision < 0 ? 1 - clamp((now - card.decidedAt) / 0.35) : clamp(entrance.value)
    }

    override func accessibilityPerformEscape() -> Bool {
        finish()
        return true
    }

    override var accessibilityViewIsModal: Bool {
        get { true }
        set {}
    }
}

/// Angebot auf der Startseite. Es drängt sich nicht auf und erscheint nur einmal.
final class TutorialOffer: UIView {
    var onAnswer: ((_ isWanted: Bool) -> Void)?

    private let picture = UIImageView(image: ModePicture.draw(54, ModePicture.paintSwipe))
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let yes = UIButton(type: .system)
    private let no = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.ink
        layer.cornerRadius = 26
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 22
        layer.shadowOffset = CGSize(width: 0, height: 8)
        titleLabel.text = "Kurz zeigen, wie es geht?"
        titleLabel.font = Theme.text(18, .bold, max: 21)
        detailLabel.text = "Drei Schritte, keine halbe Minute."
        detailLabel.font = Theme.text(14, max: 17)
        detailLabel.alpha = 0.74
        for label in [titleLabel, detailLabel] {
            label.textColor = Theme.paper
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            addSubview(label)
        }
        addSubview(picture)
        for (button, title, color, text) in [(no, "Nein danke", Theme.paper.withAlphaComponent(0.14), Theme.paper), (yes, "Zeigen", Theme.light, Theme.ink)] {
            var style = UIButton.Configuration.filled()
            style.baseBackgroundColor = color
            style.baseForegroundColor = text
            style.background.cornerRadius = 16
            style.cornerStyle = .fixed
            style.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: Theme.text(16, .bold, max: 19)]))
            button.configuration = style
            addSubview(button)
        }
        yes.accessibilityIdentifier = "einfuehrung-ja"
        no.accessibilityIdentifier = "einfuehrung-nein"
        yes.addAction(UIAction { [weak self] _ in self?.onAnswer?(true) }, for: .touchUpInside)
        no.addAction(UIAction { [weak self] _ in self?.onAnswer?(false) }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    static let height: CGFloat = 146

    override func layoutSubviews() {
        super.layoutSubviews()
        let margin: CGFloat = 14, width = bounds.width - 2 * margin
        picture.frame = CGRect(x: margin, y: 14, width: 54, height: 54)
        let x = picture.frame.maxX + 12, title = titleLabel.font.lineHeight, line = detailLabel.font.lineHeight, y = 14 + (54 - title - line - 2) / 2
        titleLabel.frame = CGRect(x: x, y: y, width: bounds.width - x - margin, height: title)
        detailLabel.frame = CGRect(x: x, y: y + title + 2, width: bounds.width - x - margin, height: line)
        let half = (width - 8) / 2
        no.frame = CGRect(x: margin, y: bounds.height - 14 - 48, width: half, height: 48)
        yes.frame = CGRect(x: margin + half + 8, y: bounds.height - 14 - 48, width: half, height: 48)
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 26).cgPath
    }
}
