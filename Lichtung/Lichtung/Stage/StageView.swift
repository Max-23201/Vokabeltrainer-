import UIKit

/// Bühne: ein Foto nach dem anderen. Links zerfällt es zu Staub, rechts bleibt es im Licht.
final class StageView: UIView {
    enum Exit { case back, finished }

    var onExit: ((Exit) -> Void)?
    var onDecide: ((PhotoItem, Verdict) -> Void)?

    private let library: PhotoLibrary
    private let textures: TextureStore
    private let haptics: Haptics
    private var video: VideoFeed?
    /// Gehört über den Staub. Deshalb legt der Aufrufer die Ansicht dorthin.
    let controls = VideoControls()
    /// Video, das gerade geladen wird, und seit wann
    private var awaited: (item: PhotoItem, since: Double, hasFailed: Bool)?
    private var hasSound = false { didSet { if hasSound != oldValue { updateElements() } } }
    private var renderer: DustRenderer?

    private let glow = [UIImageView(), UIImageView()]
    private var glowIndex = 0
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let backButton = UIButton(type: .system)
    private let undoButton = UIButton(type: .system)
    private let seesaw = SeesawBar()
    /// Ersatz, falls kein Metal zur Verfügung steht
    private let plainPhoto = UIImageView()
    private let cardElement = UIAccessibilityElement(accessibilityContainer: NSObject())

    // Sitzung
    private var stack: Stack?
    private var queue: [PhotoItem] = []
    private var position = 0
    private var history: [(item: PhotoItem, verdict: Verdict)] = []
    private var keptCount = 0
    private var grids: [PhotoItem: PixelGrid] = [:]
    private var glows: [PhotoItem: UIImage] = [:]
    private var requestedGrids = Set<PhotoItem>()

    // Bewegung
    private var cards: [PhotoCard] = []
    private var leaving: [PhotoCard] = []
    private var entrance = Spring(0, stiffness: 120, damping: 17)
    private var balance = Spring(0, stiffness: 260, damping: 19)
    private var barReveal = Spring(0, stiffness: 170, damping: 22)
    private var lightRight = Spring(0, stiffness: 90, damping: 13)
    private var lightLeft = Spring(0, stiffness: 90, damping: 14)
    private var drag: Drag?
    private var pinch: (card: PhotoCard, anchor: CGPoint, center: CGPoint, offset: CGPoint)?
    private var demoStart: Double?
    private var demoAt: Double?
    private var releaseBalanceAt: Double?
    private var finishAt: Double?
    private var startTime = 0.0
    private(set) var isRunning = false
    private var isClosing = false
    private var pauseVideoUntil = 0.0

    /// Bilder, die gezeichnet wurden, seit alles stillsteht
    private var stillFrames = 0

    /// Nichts bewegt sich außer den Schwebeteilchen. Dann genügen weniger Bilder pro Sekunde.
    var isCalm: Bool {
        drag == nil && pinch == nil && demoStart == nil && releaseBalanceAt == nil && leaving.isEmpty
            && cards.allSatisfy(\.isAtRest) && cards.first?.item.isVideo != true
            && [entrance, balance, barReveal, lightRight, lightLeft].allSatisfy(\.isAtRest)
    }

    // Schwebeteilchen
    private var motes: [(item: PhotoItem, mote: DustRenderer.Mote)] = []
    private var moteBuffer: MTLBuffer?

    private struct Drag {
        let touch: UITouch
        let card: PhotoCard
        let start: CGPoint
        var samples: [(time: Double, point: CGPoint)]
    }

    init(library: PhotoLibrary, textures: TextureStore, haptics: Haptics) {
        self.library = library
        self.textures = textures
        self.haptics = haptics
        super.init(frame: .zero)
        textures.onLoad = { [weak self] in self?.stillFrames = 0 }
        backgroundColor = Theme.ink
        clipsToBounds = true
        isMultipleTouchEnabled = true

        for view in glow {
            view.contentMode = .scaleToFill
            view.alpha = 0
            addSubview(view)
        }
        plainPhoto.contentMode = .scaleAspectFit
        addSubview(plainPhoto)

        titleLabel.font = Theme.text(16, .semibold)
        subtitleLabel.font = Theme.text(13)
        for label in [titleLabel, subtitleLabel] {
            label.textColor = .white
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            addSubview(label)
        }
        subtitleLabel.alpha = 0.74
        RoundButton.style(backButton, symbol: "chevron.left", label: "Zurück", identifier: "zurueck")
        RoundButton.style(undoButton, symbol: "arrow.uturn.backward", label: "Rückgängig", identifier: "rueckgaengig")
        addSubview(backButton)
        addSubview(undoButton)
        backButton.addAction(UIAction { [weak self] _ in self?.leave() }, for: .touchUpInside)
        undoButton.addAction(UIAction { [weak self] _ in self?.undo() }, for: .touchUpInside)
        seesaw.onTap = { [weak self] direction in self?.nudge(direction) }
        controls.sound.addAction(UIAction { [weak self] _ in self?.toggleSound() }, for: .touchUpInside)
        addSubview(seesaw)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:)))
        addGestureRecognizer(pinch)
        cardElement.accessibilityContainer = self
        cardElement.accessibilityTraits = .image
        cardElement.accessibilityIdentifier = "foto"
        cardElement.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Weg") { [weak self] _ in self?.nudge(-1); return true },
            UIAccessibilityCustomAction(name: "Bleibt") { [weak self] _ in self?.nudge(1); return true },
            UIAccessibilityCustomAction(name: "Rückgängig") { [weak self] _ in self?.undo(); return true },
        ]
        updateElements()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func use(_ renderer: DustRenderer?) {
        self.renderer = renderer
        textures.renderer = renderer
        if let renderer, video == nil { video = VideoFeed(device: renderer.device) }
    }

    // MARK: Aufbau

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = safeAreaInsets.top + 6
        backButton.frame = CGRect(x: 10, y: top, width: 46, height: 46)
        undoButton.frame = CGRect(x: bounds.width - 56, y: top, width: 46, height: 46)
        let title = titleLabel.font.lineHeight, subtitle = subtitleLabel.font.lineHeight
        let y = top + (46 - title - subtitle - 1) / 2
        titleLabel.frame = CGRect(x: 64, y: y, width: bounds.width - 128, height: title)
        subtitleLabel.frame = CGRect(x: 64, y: y + title + 1, width: bounds.width - 128, height: subtitle)
        for view in glow { view.frame = bounds.insetBy(dx: -bounds.width * 0.06, dy: -bounds.height * 0.06) }
        layoutBar()
    }

    private var barHeight: CGFloat { Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom }

    private func layoutBar() {
        // Schwingt der Balken beim Aufgehen über, dehnt er sich, statt unten eine Lücke zu lassen.
        let height = barHeight
        seesaw.frame = CGRect(x: 0, y: bounds.height - height * barReveal.value, width: bounds.width, height: height * max(1, barReveal.value))
        seesaw.update(balance: balance.value)
    }

    /// Größe und Mitte eines Fotos, das ruhig auf der Bühne liegt
    private func place(_ item: PhotoItem) -> CGRect {
        let top = safeAreaInsets.top + 66, bottom = bounds.height - barHeight - 16
        let area = CGRect(x: 14, y: top, width: bounds.width - 28, height: max(80, bottom - top))
        let scale = min(area.width / CGFloat(item.width), area.height / CGFloat(item.height))
        let size = CGSize(width: CGFloat(item.width) * scale, height: CGFloat(item.height) * scale)
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func pixels(for item: PhotoItem, factor: CGFloat = 1) -> CGSize {
        let size = place(item).size, scale = traitCollection.displayScale * factor
        return CGSize(width: min(4096, size.width * scale), height: min(4096, size.height * scale))
    }

    // MARK: Sitzung

    /// Lädt die ersten Fotos schon, während die Schicht noch aufgeht.
    func prepare(_ stack: Stack) {
        self.stack = stack
        queue = stack.openItems
        position = 0
        history = []
        keptCount = 0
        cards = []
        leaving = []
        motes = []
        moteBuffer = nil
        grids = [:]
        glows = [:]
        requestedGrids = []
        finishAt = nil
        haptics.prepare()
        preload()
    }

    func start(now: Double) {
        startTime = now
        isRunning = true
        isClosing = false
        barReveal.snap(to: 0)
        barReveal.target = 1
        balance.snap(to: 0)
        entrance.snap(to: 0)
        entrance.target = 1
        lightLeft.snap(to: 0)
        lightRight.snap(to: 0)
        refill()
        cards.first?.rise.snap(to: 1)
        updateInfo()
        let seen = UserDefaults.standard.bool(forKey: "demoGezeigt")
        demoAt = !seen && !Motion.isReduced && !UIAccessibility.isVoiceOverRunning ? now + 0.95 : nil
        UIAccessibility.post(notification: .screenChanged, argument: cardElement)
    }

    func close() {
        guard isRunning, !isClosing else { return }
        isClosing = true
        barReveal.target = 0
        entrance.target = 0
        entrance.velocity = -3
        demoStart = nil
        demoAt = nil
        drag = nil
        haptics.sand(0)
        showGlow(nil)
    }

    func stop() {
        isRunning = false
        cards = []
        leaving = []
        motes = []
        moteBuffer = nil
        video?.stop()
        awaited = nil
        controls.isHidden = true
        controls.set(mark: .none, animated: false)
        textures.keep(only: [])
        plainPhoto.image = nil
    }

    func setPaused(_ paused: Bool) {
        video?.setPaused(paused)
        stillFrames = 0
        if paused { haptics.sand(0) }
    }

    private func leave() {
        haptics.tap()
        onExit?(.back)
    }

    private func refill() {
        while cards.count < 3, position + cards.count < queue.count { cards.append(PhotoCard(queue[position + cards.count])) }
        cards.first?.rise.target = 1
        preload()
        updateHeader()
        showGlow(cards.first?.item)
        playVideoIfNeeded()
    }

    private func preload() {
        let near = Array(queue[max(0, position - 2)..<min(queue.count, position + 5)])
        textures.keep(only: near + leaving.map(\.item))
        guard bounds.width > 0 else { return }
        for item in near { textures.load(item, pixels: pixels(for: item)) }
        let missing = near.filter { !requestedGrids.contains($0) }
        guard !missing.isEmpty else { return }
        requestedGrids.formUnion(missing)
        Task { [weak self] in
            guard let library = self?.library else { return }
            let found = await library.pixelGrids(for: missing, columns: 24, rows: 32)
            let images = await Task.detached(priority: .userInitiated) { found.mapValues { $0.glow() } }.value
            guard let self else { return }
            self.grids.merge(found) { $1 }
            for (item, image) in images { self.glows[item] = image }
            if let item = self.cards.first?.item, missing.contains(item) { self.showGlow(item) }
        }
    }

    private var glowItem: PhotoItem?

    private func showGlow(_ item: PhotoItem?) {
        guard let item, let image = glows[item] else {
            if item == nil {
                glowItem = nil
                UIView.animate(withDuration: 0.4) { self.glow.forEach { $0.alpha = 0 } }
            }
            return
        }
        guard glowItem != item else { return }
        glowItem = item
        glowIndex ^= 1
        glow[glowIndex].image = image
        UIView.animate(withDuration: 0.7, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.glow[self.glowIndex].alpha = 0.46
            self.glow[self.glowIndex ^ 1].alpha = 0
        }
    }

    private func updateHeader() {
        undoButton.isEnabled = !history.isEmpty
        guard let stack else { return }
        if let item = cards.first?.item {
            titleLabel.text = Format.moment(item.date)
            var parts = [Format.size(item.bytes), "\(position + 1) von \(Format.integer(queue.count))"]
            if item.isVideo { parts.insert(Format.duration(item.duration), at: 0) }
            if item.isFavorite { parts.append("Favorit") }
            subtitleLabel.text = parts.joined(separator: ", ")
            cardElement.accessibilityLabel = "\(item.isVideo ? "Video" : "Foto") vom \(Format.moment(item.date))"
            cardElement.accessibilityHint = (item.isVideo ? "Tippen hält das Video an oder startet es. " : "") + "Nach links wischen löscht, nach rechts wischen behält."
        } else {
            titleLabel.text = stack.name
            subtitleLabel.text = "Alles sortiert"
            cardElement.accessibilityLabel = "Alles sortiert"
            cardElement.accessibilityHint = nil
        }
        updateCardValue()
        if let item = cards.first?.item { cardElement.accessibilityFrameInContainerSpace = place(item) }
    }

    private func updateInfo() {
        let marked = library.marked
        seesaw.setInfo(
            gone: marked.isEmpty ? "Links" : "\(Format.integer(marked.count)), \(Format.size(marked.totalBytes))",
            stay: keptCount == 0 ? "Rechts" : Format.integer(keptCount)
        )
    }

    private func playVideoIfNeeded() {
        guard let video else { return }
        guard let item = cards.first?.item, item.isVideo else {
            if video.itemID != nil, !leaving.contains(where: { $0.item.id == video.itemID }) { video.stop() }
            return
        }
        guard video.itemID != item.id else { return }
        awaited = (item, CACurrentMediaTime(), false)
        library.playerItem(for: item) { [weak self] playerItem in
            guard let self, self.isRunning, self.cards.first?.item === item else { return }
            if let playerItem {
                self.awaited = nil
                self.video?.play(playerItem, for: item)
            } else {
                self.awaited?.hasFailed = true
            }
        }
    }

    // MARK: Video bedienen

    /// Der Tonknopf liegt in einer anderen Ansicht und steht nur bei Videos in der Vorlesereihenfolge.
    private func updateElements() {
        accessibilityElements = [backButton, titleLabel, subtitleLabel, undoButton] + (hasSound ? [controls.sound] : []) + [cardElement, seesaw]
    }

    private func toggleSound() {
        guard let video, video.itemID != nil, video.itemID == cards.first?.item.id else { return }
        video.isMuted.toggle()
        haptics.tap()
    }

    private func togglePlayback() {
        guard let video, let item = cards.first?.item, item.isVideo else { return }
        if video.itemID == item.id {
            video.setPlaying(!video.isPlaying)
            haptics.tap()
        } else if awaited?.hasFailed == true {
            haptics.tap()
            playVideoIfNeeded()
        }
    }

    private func updateControls(now: Double) {
        guard let video, let card = cards.first, card.item.isVideo else {
            controls.isHidden = true
            controls.set(mark: .none, animated: false)
            hasSound = false
            return
        }
        let isReady = video.itemID == card.item.id, mark: VideoControls.Mark
        if isReady {
            mark = video.isPlaying ? .none : .paused
        } else if let awaited, awaited.item === card.item {
            // Kurzes Laden braucht kein Zeichen.
            mark = awaited.hasFailed ? .unavailable : now - awaited.since > 0.7 ? .loading : .none
        } else {
            mark = .none
        }
        // Beim Wegziehen, Zerfallen und Vergrößern gehört das Bild allein dem Video.
        let pull = abs(card.x.value) / (Double(bounds.width) * 0.18), isZoomed = pinch != nil || !card.zoom.isAtRest
        let alpha = isZoomed ? 0 : (1 - clamp(pull)) * clamp((entrance.value - 0.85) / 0.1) * clamp((card.rise.value - 0.85) / 0.1) * (1 - clamp(card.dust * 6))
        let isNew = mark != controls.mark
        controls.follow(place(card.item), offset: CGPoint(x: card.x.value, y: card.y.value), alpha: alpha, isReady: isReady)
        controls.set(isMuted: video.isMuted)
        controls.set(mark: mark)
        hasSound = isReady
        if isNew { updateCardValue() }
    }

    private func updateCardValue() {
        guard let item = cards.first?.item, item.isVideo else { return cardElement.accessibilityValue = nil }
        switch controls.mark {
        case .none: cardElement.accessibilityValue = "läuft"
        case .paused: cardElement.accessibilityValue = "angehalten"
        case .loading: cardElement.accessibilityValue = "wird geladen"
        case .unavailable: cardElement.accessibilityValue = "nicht verfügbar"
        }
    }

    // MARK: Entscheiden

    private func decide(_ direction: Int, speed: Double = 0, now: Double = CACurrentMediaTime()) {
        guard !cards.isEmpty else { return }
        let card = cards.removeFirst(), item = card.item, verdict: Verdict = direction < 0 ? .drop : .keep
        demoStart = nil
        demoAt = nil
        history.append((item, verdict))
        position += 1
        if direction > 0 { keptCount += 1 }
        onDecide?(item, verdict)
        // Ein weggewischtes Video soll nicht weiterreden.
        video?.isMuted = true

        card.decision = direction
        card.speed = speed
        card.decidedAt = now
        card.nudge = nil
        leaving.append(card)
        balance.target = Double(direction) * 1.2
        releaseBalanceAt = now + 0.15
        if direction > 0 {
            haptics.stay()
            lightRight.velocity += 5.5
            card.x.tune(stiffness: 60, damping: 13)
            card.x.target = Double(bounds.width) * 1.5
            card.x.velocity = max(speed, 700)
        } else {
            haptics.crumble()
            lightLeft.velocity += 3
            leaveMotes(of: item)
        }
        refill()
        updateInfo()
        if cards.isEmpty { finishAt = now + (direction < 0 ? 1.05 : 0.65) }
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: direction < 0 ? "Weg" : "Bleibt")
        }
    }

    private func nudge(_ direction: Int) {
        guard isRunning, !isClosing, drag == nil, pinch == nil, let card = cards.first, card.nudge == nil, card.healsSince == nil || card.dust < 0.2 else { return }
        demoStart = nil
        demoAt = nil
        card.healsSince = nil
        card.nudge = (direction, CACurrentMediaTime())
    }

    func undo() {
        guard isRunning, !isClosing, drag == nil, let last = history.popLast() else { return }
        demoStart = nil
        demoAt = nil
        finishAt = nil
        haptics.tap()
        leaving.removeAll { $0.item === last.item }
        onDecide?(last.item, .open)
        if last.verdict == .keep { keptCount -= 1 }
        position -= 1
        motes.removeAll { $0.item === last.item }
        uploadMotes()

        for card in cards {
            card.rise.target = 0
            card.x.target = 0
            card.nudge = nil
        }
        let card = PhotoCard(last.item)
        card.rise.snap(to: 1)
        if last.verdict == .drop {
            // Der Staub findet zurück.
            card.healsSince = CACurrentMediaTime()
            card.dust = Motion.isReduced ? 0 : 1
            card.x = Spring(-70, stiffness: 60, damping: 15)
        } else {
            card.x = Spring(Double(bounds.width) * 1.4, stiffness: 120, damping: 18)
        }
        card.x.target = 0
        cards.insert(card, at: 0)
        if cards.count > 3 { cards.removeLast() }
        balance.velocity = last.verdict == .keep ? -5 : 5
        preload()
        updateHeader()
        updateInfo()
        showGlow(last.item)
        playVideoIfNeeded()
    }

    private func leaveMotes(of item: PhotoItem) {
        guard !Motion.isReduced, let grid = grids[item] else { return }
        let frame = place(item), birth = Float(CACurrentMediaTime() - startTime)
        for _ in 0..<9 {
            let u = Double.random(in: 0...1), v = Double.random(in: 0...1)
            let point = CGPoint(x: frame.midX + (u - 0.5) * frame.width * 0.9, y: frame.minY + v * frame.height)
            motes.append((item, .init(position: point, seed: .random(in: 0...1), birth: birth, color: grid.color(u, v))))
        }
        if motes.count > 420 { motes.removeFirst(motes.count - 420) }
        uploadMotes()
    }

    private func uploadMotes() {
        moteBuffer = renderer?.makeBuffer(motes.flatMap { entry -> [Float] in
            let m = entry.mote
            return [Float(m.position.x), Float(m.position.y), m.seed, m.birth, m.color.x, m.color.y, m.color.z, 1]
        })
    }

    // MARK: Berührung

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isRunning, !isClosing, drag == nil, pinch == nil, let touch = touches.first, let card = cards.first,
              card.healsSince == nil || card.dust < 0.2 else { return }
        let point = touch.location(in: self), frame = place(card.item)
        guard point.y < bounds.height - barHeight else { return }
        demoStart = nil
        demoAt = nil
        card.nudge = nil
        card.healsSince = nil
        card.grip = point.y > frame.midY + frame.height * 0.18 ? -1 : 1
        drag = Drag(touch: touch, card: card, start: CGPoint(x: point.x - card.x.value, y: point.y - card.y.value), samples: [(touch.timestamp, point)])
        UserDefaults.standard.set(true, forKey: "demoGezeigt")
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var current = drag, touches.contains(current.touch) else { return }
        let point = current.touch.location(in: self)
        current.card.x.snap(to: Double(point.x - current.start.x))
        current.card.y.snap(to: Double(point.y - current.start.y) * 0.55)
        current.samples.append((current.touch.timestamp, point))
        if current.samples.count > 6 { current.samples.removeFirst() }
        drag = current
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { release(touches, cancelled: true) }

    private func release(_ touches: Set<UITouch>, cancelled: Bool) {
        guard let current = drag, touches.contains(current.touch) else { return }
        drag = nil
        haptics.sand(0)
        let card = current.card, width = Double(bounds.width)
        let first = current.samples[0], last = current.samples[current.samples.count - 1], time = max(0.008, last.time - first.time)
        let speed = CGPoint(x: (last.point.x - first.point.x) / time, y: (last.point.y - first.point.y) / time)
        let dx = card.x.value, dy = Double(last.point.y - current.start.y)

        if !cancelled {
            // Kräftig nach unten gezogen: zurück zur Übersicht
            if dy > Double(bounds.height) * 0.16, dy > abs(dx) * 1.6, speed.y > -100 {
                leave()
                return
            }
            let isFar = abs(dx) > width * 0.27 && dx * speed.x > -200 * abs(dx) / width
            let isFast = abs(speed.x) > 520 && dx * speed.x > 0 && abs(dx) > 18 && abs(speed.x) > abs(speed.y) * 0.8
            if isFar || isFast {
                decide(isFar ? (dx < 0 ? -1 : 1) : (speed.x < 0 ? -1 : 1), speed: speed.x)
                return
            }
            let isTap = abs(dx) < 6 && abs(dy) < 6 && last.time - first.time < 0.35
            if isTap, place(card.item).insetBy(dx: -8, dy: -8).contains(last.point) { togglePlayback() }
        }
        card.x.tune(stiffness: 230, damping: 21)
        card.x.target = 0
        card.x.velocity = speed.x * 0.4
        card.y.target = 0
    }

    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            guard isRunning, !isClosing, let card = cards.first, card.healsSince == nil else { return }
            if let current = drag {
                drag = nil
                haptics.sand(0)
                current.card.dust = 0
            }
            demoStart = nil
            demoAt = nil
            let frame = place(card.item)
            pinch = (card, gesture.location(in: self), CGPoint(x: frame.midX, y: frame.midY), CGPoint(x: card.x.value, y: card.y.value))
            textures.load(card.item, pixels: pixels(for: card.item, factor: 2.6), large: true)
        case .changed:
            guard let pinch, gesture.numberOfTouches >= 2 else { return }
            let point = gesture.location(in: self), scale = max(0.75, min(6, Double(gesture.scale)))
            // Der Punkt zwischen den Fingern bleibt unter den Fingern.
            let origin = CGPoint(x: pinch.center.x + pinch.offset.x, y: pinch.center.y + pinch.offset.y)
            pinch.card.zoom.snap(to: scale)
            pinch.card.x.snap(to: Double(point.x) + Double(origin.x - pinch.anchor.x) * scale - Double(pinch.center.x))
            pinch.card.y.snap(to: Double(point.y) + Double(origin.y - pinch.anchor.y) * scale - Double(pinch.center.y))
        default:
            guard let pinch else { return }
            self.pinch = nil
            pinch.card.zoom.target = 1
            pinch.card.x.tune(stiffness: 260, damping: 26)
            pinch.card.x.target = 0
            pinch.card.y.target = 0
        }
    }

    // MARK: Takt

    func tick(_ beat: Beat, into dust: DustView) {
        guard isRunning else { return }
        let dt = beat.dt, now = beat.now, width = Double(bounds.width)
        entrance.step(dt)
        barReveal.step(dt)

        if let demoAt, now >= demoAt {
            self.demoAt = nil
            if history.isEmpty, drag == nil, pinch == nil {
                demoStart = now
                UserDefaults.standard.set(true, forKey: "demoGezeigt")
            }
        }
        if let finishAt, now >= finishAt {
            self.finishAt = nil
            if cards.isEmpty { onExit?(.finished) }
        }

        let top = cards.first
        if let top, let nudge = top.nudge {
            let q = clamp((now - nudge.start) / 0.23)
            top.x.snap(to: Double(nudge.direction) * width * 0.30 * smooth(q))
            if q >= 1 { decide(nudge.direction, speed: Double(nudge.direction) * 500, now: now) }
        }
        if let start = demoStart, let top {
            let q = now - start
            if q < 1.35 {
                top.x.snap(to: -0.29 * width * pow(sin(clamp(q / 1.35) * .pi), 1.3))
            } else if q < 2.6 {
                top.x.snap(to: 0.27 * width * pow(sin(clamp((q - 1.35) / 1.25) * .pi), 1.3))
            } else {
                top.x.snap(to: 0)
                demoStart = nil
            }
        }
        for card in cards {
            card.rise.step(dt)
            card.x.step(dt)
            card.y.step(dt)
            card.zoom.step(dt)
            if let since = card.healsSince {
                let q = clamp((now - since) / 0.95)
                card.dust = Motion.isReduced ? 0 : 1 - (q < 0.5 ? 2 * q * q : 1 - pow(-2 * q + 2, 2) / 2)
                if q >= 1 {
                    card.healsSince = nil
                    card.dust = 0
                }
            }
        }

        // Licht, Wippe und Zerfall folgen dem obersten Foto.
        var pullRight = 0.0, pullLeft = 0.0
        if let card = cards.first, card.healsSince == nil {
            let isZoomed = pinch != nil || !card.zoom.isAtRest
            let d = isZoomed ? 0 : card.x.value / (width * 0.32)
            card.dust = Motion.isReduced ? 0 : PhotoCard.dust(forPull: d)
            if drag != nil || demoStart != nil || card.nudge != nil {
                balance.value = mix(balance.value, clamp(d, -1, 1), 1 - exp(-dt * 26))
                balance.velocity = 0
                balance.target = balance.value
                releaseBalanceAt = nil
            }
            pullRight = clamp(d)
            pullLeft = clamp(-d)
        }
        if drag == nil, demoStart == nil, cards.first?.nudge == nil, releaseBalanceAt.map({ now >= $0 }) ?? true {
            balance.target = 0
            releaseBalanceAt = nil
        }
        balance.step(dt)
        if drag != nil || demoStart != nil { haptics.sand((cards.first?.dust ?? 0) * 2) }
        lightRight.target = pullRight
        lightLeft.target = pullLeft
        lightRight.step(dt)
        lightLeft.step(dt)
        lightRight.value = max(0, lightRight.value)
        lightLeft.value = max(0, lightLeft.value)

        leaving.removeAll { card in
            let age = now - card.decidedAt
            if card.decision > 0 {
                card.x.step(dt)
                return card.x.value > width * 1.38 || age > 2
            }
            card.speed *= exp(-dt * 7)
            card.x.value += clamp(card.speed, -900, 0) * dt * 0.35
            card.y.step(dt)
            card.dust += dt * (0.62 + 0.5 * age)
            return card.dust >= 1
        }

        // Folgt kein weiteres Video, endet das weggewischte mit seinem Staub.
        if let video, let id = video.itemID, cards.first?.item.id != id, !leaving.contains(where: { $0.item.id == id }) { video.stop() }

        layoutBar()
        updateControls(now: now)
        video?.refresh()
        draw(beat, into: dust)
    }

    private func draw(_ beat: Beat, into dust: DustView) {
        guard dust.renderer != nil else { return drawPlain() }
        // Ein ruhendes Foto ohne Schwebeteilchen muss nicht ständig neu gezeichnet werden.
        let isStill = isCalm && moteBuffer == nil
        if !isStill { stillFrames = 0 }
        guard stillFrames < 3 else { return }
        let isDrawn = dust.render(time: beat.now - startTime) { pass in
            pass.drawLight(right: lightRight.value * 0.95, left: lightLeft.value)
            if let moteBuffer { pass.draw(motes: moteBuffer, count: motes.count, light: lightRight.value, alpha: clamp(entrance.value)) }
            // Das nächste Foto rückt schon nach, während das oberste gezogen wird.
            let isZoomed = pinch != nil
            let advance = cards.first.map { isZoomed ? 0 : clamp(abs($0.x.value) / (Double(bounds.width) * 0.5)) * 0.55 } ?? 0
            for (index, card) in cards.enumerated().reversed() {
                if index > 1, leaving.isEmpty { continue }
                var rise = card.rise.value
                if index == 1, cards[0].healsSince == nil { rise = max(rise, advance) }
                draw(card, rise: rise, isLeaving: false, in: pass)
            }
            for card in leaving { draw(card, rise: 1, isLeaving: true, in: pass) }
            pass.drawLight(right: lightRight.value * 0.16, left: 0)
        }
        if isDrawn, isStill { stillFrames += 1 }
    }

    private func draw(_ card: PhotoCard, rise: Double, isLeaving: Bool, in pass: DustRenderer.Pass) {
        let frame = place(card.item), width = Double(bounds.width), height = Double(bounds.height)
        let a = clamp(rise, 0, 1.06), d = card.x.value / width, e = 1 - entrance.value
        let zoom = card.zoom.value, isZoomed = abs(zoom - 1) > 0.001
        let down = isLeaving ? 0 : e * height * 0.42

        var look = DustRenderer.Card()
        look.center = CGPoint(x: Double(frame.midX), y: Double(frame.midY) + (1 - a) * 16 + down)
        look.size = frame.size
        look.offset = CGPoint(x: card.x.value, y: card.y.value)
        look.rotation = isZoomed ? .zero : SIMD3(-card.y.value / height * 0.5 - e * 0.5, d * 0.5, d * 0.24 * card.grip - e * 0.10)
        look.scale = (0.925 + 0.075 * a) * (1 - 0.18 * e) * zoom
        look.progress = card.dust
        look.seed = card.seed
        look.radius = 26 / max(1, zoom)
        look.brightness = mix(0.34, 1, clamp(a))
        look.light = isZoomed ? 0 : clamp(d * 3.1)
        look.gloss = 1.35 - d * 2.1
        look.alpha = smooth(entrance.value * 2.2)
        if Motion.isReduced, isLeaving {
            look.progress = 0
            look.alpha *= card.decision < 0 ? 1 - clamp((CACurrentMediaTime() - card.decidedAt) / 0.3) : 1
        }

        var texture = textures.texture(for: card.item)
        if card.item.isVideo, let video, video.itemID == card.item.id, let frame = video.texture {
            texture = frame
            look.quarterTurns = video.quarterTurns
        }
        pass.draw(look, texture: texture)
    }

    private func drawPlain() {
        guard let card = cards.first else {
            plainPhoto.image = nil
            return
        }
        if plainPhoto.tag != card.item.hashValue {
            plainPhoto.tag = card.item.hashValue
            plainPhoto.image = nil
            library.image(for: card.item, pixels: pixels(for: card.item), fill: false) { [weak self] image, _ in
                if self?.plainPhoto.tag == card.item.hashValue { self?.plainPhoto.image = image }
            }
        }
        plainPhoto.transform = .identity
        plainPhoto.frame = place(card.item)
        plainPhoto.transform = CGAffineTransform(translationX: card.x.value, y: card.y.value).rotated(by: card.x.value / Double(bounds.width) * 0.24)
    }

    override func accessibilityPerformEscape() -> Bool {
        leave()
        return true
    }

    override var accessibilityViewIsModal: Bool {
        get { true }
        set {}
    }
}
