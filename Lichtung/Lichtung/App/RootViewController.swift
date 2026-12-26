import PhotosUI
import UIKit

/// Hält alle Bildschirme zusammen und gibt den Takt vor.
final class RootViewController: UIViewController {
    private enum Screen { case launching, welcome, home, opening, stage, closing, review, finale }

    private var screen = Screen.launching {
        didSet {
            guard screen != oldValue else { return }
            wake()
            UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
        }
    }

    private let library = PhotoLibrary()
    private let haptics = Haptics()
    private lazy var textures = TextureStore(library: library)

    private let strata = StrataView()
    private let pending = BandButton(title: "0 WEG", color: Theme.gone)
    private lazy var stage = StageView(library: library, textures: textures, haptics: haptics)
    private lazy var review = ReviewView(library: library, haptics: haptics)
    private lazy var finale = FinaleView(haptics: haptics)
    private let welcome = WelcomeView()
    private let dust = DustView()
    private let toast = ToastLabel()

    private var stacks: [String: Stack] = [:]
    private var openKey: String?
    private var needsReload = false
    private var isDeleting = false
    private var isLoading = false
    private var link: CADisplayLink?
    private var lastTime = 0.0
    private var quietSince = 0.0
    private var isCalm = false
    private static let lively = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    private static let calm = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    /// Höhe der Statusleiste, auch während sie ausgeblendet ist
    private var statusTop: CGFloat = 0

    // MARK: Aufbau

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.paper
        for child in [strata, pending, stage, review, finale, welcome, dust, toast] as [UIView] { view.addSubview(child) }
        for hidden in [pending, stage, review, finale, welcome, toast] as [UIView] { hidden.isHidden = true }

        strata.wake = { [weak self] in self?.wake() }
        strata.onStatusBarChange = { [weak self] in
            UIView.animate(withDuration: 0.2) { self?.setNeedsStatusBarAppearanceUpdate() }
        }
        strata.onSelect = { [weak self] key in self?.select(key) }
        strata.onOpened = { [weak self] in self?.showStage() }
        strata.onClosed = { [weak self] in self?.arriveHome() }
        pending.leading = "Prüfen und löschen"
        pending.accessibilityIdentifier = "pruefen"
        pending.addAction(UIAction { [weak self] _ in self?.showReview() }, for: .touchUpInside)
        stage.onDecide = { [weak self] item, verdict in self?.library.ledger.set(verdict, for: item) }
        stage.onExit = { [weak self] exit in self?.leaveStage(exit) }
        review.onChange = { [weak self] item, verdict in self?.library.ledger.set(verdict, for: item) }
        review.onBack = { [weak self] in self?.leaveReview() }
        review.onDelete = { [weak self] in self?.delete() }
        finale.onContinue = { [weak self] in self?.leaveFinale() }
        welcome.onStart = { [weak self] in self?.startTapped() }
        library.onUpdate = { [weak self] in self?.libraryUpdated() }
        library.onExternalChange = { [weak self] in self?.libraryChangedOutside() }

        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = Self.lively
        link.add(to: .main, forMode: .common)
        self.link = link

        // Das Übersetzen der Shader darf den Start nicht aufhalten.
        Task { [weak self] in
            let renderer = await Task.detached(priority: .userInitiated) { () -> DustRenderer? in
                do { return try DustRenderer() } catch {
                    print("Staub-Renderer nicht verfügbar: \(error)")
                    return nil
                }
            }.value
            self?.dust.renderer = renderer
            self?.stage.use(renderer)
            self?.wake()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        for child in [strata, stage, review, finale, welcome, dust] as [UIView] where child.frame != view.bounds { child.frame = view.bounds }
        let bar = Theme.bandHeight(in: view.bounds.height) + view.safeAreaInsets.bottom
        pending.bounds.size = CGSize(width: view.bounds.width, height: bar)
        pending.center = CGPoint(x: view.bounds.midX, y: view.bounds.height - bar / 2)
        toast.maxWidth = view.bounds.width - 40
        toast.top = view.safeAreaInsets.top + 8
        statusTop = max(statusTop, view.safeAreaInsets.top)
        if screen == .launching, view.bounds.width > 0, view.window != nil { begin() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if screen == .launching { begin() }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        switch screen {
        case .launching, .home, .closing, .finale: return .darkContent
        case .welcome, .opening, .stage, .review: return .lightContent
        }
    }

    /// Die Schichten laufen bis zum oberen Rand. Uhrzeit und Schrift sollen sich dort nicht überlagern.
    override var prefersStatusBarHidden: Bool { (screen == .home || screen == .closing) && strata.isUnderStatusBar }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }

    // MARK: Start

    private func begin() {
        guard screen == .launching else { return }
        switch library.access {
        case .full, .limited:
            screen = .home
            Task { await load() }
        case .undecided: showWelcome(.first)
        case .denied: showWelcome(.denied)
        }
    }

    private func load() async {
        // Nach der Zugriffsfrage melden sich Knopf und App-Wechsel zugleich.
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await library.reload()
        needsReload = false
        if library.items.isEmpty, library.access == .full {
            showWelcome(.empty)
            return
        }
        if screen == .welcome {
            UIView.transition(with: view, duration: 0.45, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.welcome.isHidden = true
                self.dust.isHidden = true
            }
            welcome.stop()
            dust.clear()
            screen = .home
        }
        guard screen == .home else { return }
        strata.show(makeRows(), animated: true, delay: 0.042)
        showPending(animated: true)
    }

    private func showWelcome(_ mode: WelcomeView.Mode) {
        screen = .welcome
        welcome.isHidden = false
        welcome.show(mode, renderer: dust.renderer, now: CACurrentMediaTime())
    }

    private func startTapped() {
        haptics.tap()
        switch library.access {
        case .undecided:
            Task {
                let access = await library.requestAccess()
                if access == .denied { showWelcome(.denied) } else { await load() }
            }
        case .denied: openSettings()
        case .full, .limited: Task { await load() }
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }

    func becomeActive() {
        stage.setPaused(false)
        library.setPaused(false)
        wake()
        if screen == .welcome, library.access == .full || library.access == .limited { Task { await load() } }
    }

    func resignActive() {
        stage.setPaused(true)
        library.setPaused(true)
        library.ledger.save()
    }

    // MARK: Übersicht

    private func libraryUpdated() {
        if screen == .home, !strata.isInTransition, !library.items.isEmpty, !strata.isEmpty { strata.show(makeRows(), animated: true) }
    }

    private func libraryChangedOutside() {
        if screen == .home, !strata.isInTransition { Task { await reloadQuietly() } } else { needsReload = true }
    }

    private func reloadQuietly() async {
        needsReload = false
        await library.reload()
        if library.items.isEmpty, library.access == .full, screen == .home { showWelcome(.empty) }
        showPending(animated: true)
    }

    private func key(of stack: Stack) -> String {
        switch stack.kind {
        case .month(let index): return "monat-\(index)"
        case .undated: return "ohne-datum"
        case .today: return "heute"
        case .recent: return "neu"
        case .random: return "zufall"
        case .screens: return "screens"
        case .videos: return "videos"
        case .large: return "gross"
        }
    }

    private func cell(for stack: Stack, color: UIColor, isInverse: Bool, isWide: Bool) -> StrataView.CellModel {
        let key = key(of: stack), tally = stack.items.tally, total = tally.count, open = tally.open
        stacks[key] = stack
        let isDone = open == 0
        let count = Format.count(total, videos: tally.videos), size = Format.size(tally.bytes)
        let leading = isDone ? "Sortiert" : (open < total ? "\(Format.integer(open)) von \(Format.integer(total)) offen" : count)
        let content = BandContent(label: stack.label, leading: leading, trailing: isWide ? size : "", color: color, isInverse: isInverse,
                                  progress: Double(total - open) / Double(max(1, total)), isDone: isDone)
        let status = isDone ? "sortiert" : (open < total ? "\(open) offen" : "noch nichts sortiert")
        return .init(key: key, content: content, accessibilityLabel: "\(stack.name), \(count), \(size), \(status)")
    }

    private func makeRows() -> [StrataView.RowModel] {
        let height = Double(view.bounds.height), top = Double(statusTop)
        stacks = [:]
        let tally = library.items.tally, count = Format.count(tally.count, videos: tally.videos), size = Format.size(tally.bytes)
        var rows = [StrataView.RowModel(key: "marke", height: top + clamp(height * 0.135, 96, 124), cells: [
            .init(key: "marke", content: BandContent(label: "LICHTUNG", leading: count, trailing: size, color: Theme.paper, topInset: top),
                  accessibilityLabel: "Lichtung, \(count), \(size)", isSelectable: false),
        ])]
        if library.access == .limited {
            rows.append(.init(key: "mehr", height: 92, cells: [
                .init(key: "mehr", content: BandContent(label: "MEHR FOTOS", leading: "Lichtung sieht nur eine Auswahl", color: Theme.light),
                      accessibilityLabel: "Mehr Fotos freigeben"),
            ]))
        }
        let specials = library.specials
        for start in stride(from: 0, to: specials.count, by: 2) {
            let pair = specials[start..<min(start + 2, specials.count)]
            rows.append(.init(key: "paar-\(pair.map { key(of: $0) }.joined())", height: clamp(height * 0.105, 84, 96),
                              cells: pair.map { cell(for: $0, color: Theme.ink, isInverse: true, isWide: pair.count == 1) }))
        }
        let tallies = library.months.map(\.items.tally), largest = Double(max(1, tallies.map(\.bytes).max() ?? 1))
        for (month, tally) in zip(library.months, tallies) {
            let share = Double(tally.bytes) / largest
            rows.append(.init(key: key(of: month), height: tally.open == 0 ? 58 : 72 + 128 * share.squareRoot(),
                              cells: [cell(for: month, color: (month.color ?? Swatch(l: 0.8, c: 0.02, h: 80)).uiColor, isInverse: false, isWide: true)]))
        }
        let freed = library.ledger.state
        if freed.freedCount > 0 {
            let parts = Format.sizeParts(freed.freedBytes)
            rows.append(.init(key: "bisher", height: 124, cells: [
                .init(key: "bisher", content: BandContent(label: "\(parts.value) \(parts.unit)", leading: "Bisher leichter",
                                                          trailing: "\(Format.integer(freed.freedCount)) losgelassen", color: Theme.paper),
                      accessibilityLabel: "Bisher \(parts.value) \(parts.unit) leichter", isSelectable: false),
            ]))
        }
        return rows
    }

    private func showPending(animated: Bool) {
        let marked = library.marked, isVisible = !marked.isEmpty && screen == .home
        if isVisible {
            pending.title = "\(Format.integer(marked.count)) WEG"
            pending.trailing = Format.size(marked.totalBytes)
            pending.accessibilityLabel = "\(Format.count(marked)) prüfen und löschen"
        }
        strata.bottomSpace = Double(isVisible ? pending.bounds.height : view.safeAreaInsets.bottom)
        let hidden = CGAffineTransform(translationX: 0, y: pending.bounds.height)
        if isVisible, pending.isHidden {
            pending.isHidden = false
            pending.transform = hidden
        }
        guard animated, !pending.isHidden else {
            pending.isHidden = !isVisible
            pending.transform = .identity
            return
        }
        UIView.animate(springDuration: 0.55, bounce: isVisible ? 0.22 : 0, options: .allowUserInteraction) {
            self.pending.transform = isVisible ? .identity : hidden
        } completion: { finished in
            if finished, !isVisible { self.pending.isHidden = true }
        }
    }

    private func arriveHome() {
        screen = .home
        openKey = nil
        showPending(animated: true)
        if needsReload { Task { await reloadQuietly() } }
    }

    private func select(_ key: String) {
        guard screen == .home else { return }
        if key == "mehr" { return offerMorePhotos() }
        guard let stack = stacks[key] else { return }
        if stack.openCount > 0 { return open(key, stack) }
        if stack.items.contains(where: { $0.verdict == .drop }) { return showReview() }

        let alert = UIAlertController(title: "\(stack.name) ist sortiert", message: "Möchtest du die \(stack.items.count == 1 ? "Aufnahme" : "Aufnahmen") noch einmal durchgehen?", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
        alert.addAction(UIAlertAction(title: "Nochmal ansehen", style: .default) { [weak self] _ in
            guard let self else { return }
            self.library.reopen(stack)
            self.strata.show(self.makeRows(), animated: true)
            self.open(key, stack)
        })
        present(alert, animated: true)
    }

    private func offerMorePhotos() {
        let alert = UIAlertController(title: "Mehr Fotos freigeben", message: "Mit vollem Zugriff kann Lichtung deine ganze Mediathek aufräumen.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Vollen Zugriff erlauben", style: .default) { [weak self] _ in self?.openSettings() })
        alert.addAction(UIAlertAction(title: "Einzelne Fotos auswählen", style: .default) { [weak self] _ in
            guard let self else { return }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self) { [weak self] _ in
                DispatchQueue.main.async { self?.libraryChangedOutside() }
            }
        })
        alert.addAction(UIAlertAction(title: "Abbrechen", style: .cancel))
        present(alert, animated: true)
    }

    // MARK: Bühne

    private func open(_ key: String, _ stack: Stack) {
        guard screen == .home else { return }
        openKey = key
        screen = .opening
        haptics.tap()
        showPending(animated: true)
        stage.prepare(stack)
        if Motion.isReduced {
            showStage()
        } else {
            strata.open(key, now: CACurrentMediaTime())
        }
    }

    private func showStage() {
        screen = .stage
        stage.isHidden = false
        if Motion.isReduced {
            stage.alpha = 0
            UIView.animate(withDuration: 0.25, animations: { self.stage.alpha = 1 }, completion: { _ in self.strata.isHidden = true })
        } else {
            stage.alpha = 1
            strata.isHidden = true
        }
        stage.start(now: CACurrentMediaTime())
    }

    private func leaveStage(_ exit: StageView.Exit) {
        guard screen == .stage else { return }
        screen = .closing
        let hasMarks = !library.marked.isEmpty
        let name = openKey.flatMap { stacks[$0]?.name }
        stage.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self else { return }
            self.stage.stop()
            self.dust.clear()
            self.strata.isHidden = false
            self.strata.show(self.makeRows(), animated: true)
            if exit == .finished, hasMarks {
                self.stage.isHidden = true
                self.strata.resetTransition()
                self.screen = .home
                self.showReview()
                return
            }
            if Motion.isReduced {
                self.strata.resetTransition()
                UIView.animate(withDuration: 0.25, animations: { self.stage.alpha = 0 }, completion: { _ in
                    self.stage.isHidden = true
                    self.arriveHome()
                })
            } else {
                self.stage.isHidden = true
                self.strata.resetTransition()
                self.strata.close(self.openKey, now: CACurrentMediaTime())
            }
            if exit == .finished, let name { self.toast.show("\(name) ist sortiert") }
        }
    }

    // MARK: Prüfen und löschen

    private func showReview() {
        guard screen == .home else { return }
        let marked = library.marked
        guard !marked.isEmpty else { return }
        screen = .review
        pending.isHidden = true
        review.isHidden = false
        review.show(marked)
        strata.isHidden = true
    }

    private func leaveReview() {
        guard screen == .review, !isDeleting else { return }
        haptics.tap()
        review.isHidden = true
        returnHome()
    }

    private func returnHome() {
        strata.isHidden = false
        strata.resetTransition()
        screen = .home
        openKey = nil
        strata.show(makeRows(), animated: true, delay: 0.026)
        showPending(animated: true)
        if needsReload { Task { await reloadQuietly() } }
    }

    private func delete() {
        guard screen == .review, !isDeleting else { return }
        isDeleting = true
        let tiles = review.visibleTiles(), doomed = library.marked
        Task {
            let grids = await library.pixelGrids(for: tiles.map(\.item), columns: 24, rows: 24)
            let result = await library.delete(doomed)
            isDeleting = false
            switch result {
            case .cancelled: break
            case .failed(let message):
                let alert = UIAlertController(title: "Löschen hat nicht geklappt", message: message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            case .deleted(let deleted):
                library.regroup()
                showFinale(deleted, tiles: tiles.map { FinaleView.Tile(item: $0.item, frame: $0.frame) }, grids: grids)
            }
        }
    }

    // MARK: Finale

    private func showFinale(_ deleted: [PhotoItem], tiles: [FinaleView.Tile], grids: [PhotoItem: PixelGrid]) {
        finale.isHidden = false
        finale.show(deleted: deleted, tiles: tiles, grids: grids, ledger: library.ledger, renderer: dust.renderer, now: CACurrentMediaTime())
        screen = .finale
        review.isHidden = true
    }

    private func leaveFinale() {
        guard screen == .finale else { return }
        haptics.tap()
        finale.leave(now: CACurrentMediaTime()) { [weak self] in
            guard let self else { return }
            self.finale.stop()
            self.dust.clear()
            self.finale.isHidden = true
            if self.library.items.isEmpty { return self.showWelcome(.empty) }
            self.strata.scrollToTop()
            self.returnHome()
        }
    }

    // MARK: Takt

    private func wake() {
        quietSince = CACurrentMediaTime()
        link?.isPaused = false
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        let beat = Beat(now: now, dt: min(0.034, max(0.001, now - lastTime)))
        lastTime = now
        switch screen {
        case .launching: break
        case .home, .opening:
            if strata.tick(beat) { quietSince = now }
            // Wenn sich nichts mehr bewegt, schläft der Takt.
            if screen == .home, now - quietSince > 1 { link.isPaused = true }
        case .stage:
            stage.tick(beat, into: dust)
        case .closing:
            stage.tick(beat, into: dust)
            _ = strata.tick(beat)
        case .review: break
        case .finale: finale.tick(beat, into: dust)
        case .welcome: welcome.tick(beat, into: dust)
        }
        let calm = screen == .stage && stage.isCalm
        if calm != isCalm {
            isCalm = calm
            link.preferredFrameRateRange = calm ? Self.calm : Self.lively
        }
    }
}

/// Kurze Meldung am oberen Rand
private final class ToastLabel: UIView {
    var maxWidth: CGFloat = 300
    var top: CGFloat = 60
    private let label = UILabel()
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.ink
        isUserInteractionEnabled = false
        label.font = Theme.text(15, .semibold)
        label.textColor = Theme.paper
        label.textAlignment = .center
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String) {
        guard let host = superview else { return }
        generation += 1
        let current = generation
        label.text = text
        let size = label.sizeThatFits(CGSize(width: maxWidth - 36, height: 60))
        bounds.size = CGSize(width: min(maxWidth, size.width + 36), height: size.height + 22)
        center = CGPoint(x: host.bounds.midX, y: top + bounds.height / 2)
        label.frame = bounds.insetBy(dx: 18, dy: 11)
        layer.cornerRadius = bounds.height / 2
        isHidden = false
        transform = CGAffineTransform(translationX: 0, y: -top - bounds.height - 10)
        UIView.animate(springDuration: 0.55, bounce: 0.25) { self.transform = .identity }
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self, self.generation == current else { return }
            UIView.animate(springDuration: 0.45, bounce: 0) {
                self.transform = CGAffineTransform(translationX: 0, y: -self.top - self.bounds.height - 10)
            } completion: { _ in
                if self.generation == current { self.isHidden = true }
            }
        }
    }
}
