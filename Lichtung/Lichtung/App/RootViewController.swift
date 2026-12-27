import PhotosUI
import UIKit

/// Hält alle Bildschirme zusammen und gibt den Takt vor.
final class RootViewController: UIViewController {
    private enum Screen { case launching, welcome, home, opening, stage, closing, review, finale, duplicates, compare, tutorial }

    private var screen = Screen.launching {
        didSet {
            guard screen != oldValue else { return }
            wake()
            finder.isResting = screen == .opening || screen == .stage || screen == .closing
            UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
        }
    }

    private let library = PhotoLibrary()
    private let haptics = Haptics()
    private lazy var textures = TextureStore(library: library)
    private(set) lazy var finder = DuplicateFinder(library: library)

    private let strata = StrataView()
    private let modes = ModeBar()
    private let pending = BandButton(title: "0 WEG", color: Theme.gone)
    private lazy var duplicates = DuplicatesView(library: library, finder: finder)
    private lazy var compare = CompareView(library: library, finder: finder, haptics: haptics)
    private lazy var stage = StageView(library: library, textures: textures, haptics: haptics)
    private lazy var review = ReviewView(library: library, haptics: haptics)
    private lazy var finale = FinaleView(haptics: haptics)
    private let welcome = WelcomeView()
    private lazy var tutorial = TutorialView(haptics: haptics)
    private var offer: TutorialOffer?
    private let dust = DustView()
    private let toast = ToastLabel()

    private var stacks: [String: Stack] = [:]
    private var openKey: String?
    /// Aufgeklapptes Jahr oder „extras“
    private var unfolded: String?
    private var isDuplicatesRefreshScheduled = false
    private var needsReload = false
    private var isDeleting = false
    private var isLoading = false
    private var link: CADisplayLink?
    private var lastTime = 0.0
    private var quietSince = 0.0
    private var isCalm = false
    private static let lively = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
    private static let calm = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
    private var modesHeight: CGFloat { view.safeAreaInsets.top + ModeBar.height }

    // MARK: Aufbau

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.paper
        for child in [strata, duplicates, pending, modes, stage, review, compare, finale, tutorial, welcome, dust, stage.controls, toast] as [UIView] { view.addSubview(child) }
        for hidden in [duplicates, pending, stage, review, compare, finale, tutorial, welcome, toast] as [UIView] { hidden.isHidden = true }

        strata.wake = { [weak self] in self?.wake() }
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
        modes.onSelect = { [weak self] mode in self?.select(mode) }
        duplicates.onOpen = { [weak self] group, item in self?.openCompare(group, item) }
        duplicates.onDelete = { [weak self] group in self?.deleteDuplicates(of: group) }
        duplicates.onDeleteAll = { [weak self] in self?.deleteDuplicates(of: nil) }
        duplicates.onSeparate = { [weak self] group in self?.keepAll(group) }
        compare.onClose = { [weak self] in self?.closeCompare() }
        compare.onDelete = { [weak self] group in self?.deleteDuplicates(of: group) }
        tutorial.onFinish = { [weak self] in self?.leaveTutorial() }
        finder.onChange = { [weak self] in self?.duplicatesChanged() }
        library.onSettled = { [weak self] in
            // Im Stromsparmodus beginnt die Suche erst, wenn jemand die Doppelten sehen will.
            if !ProcessInfo.processInfo.isLowPowerModeEnabled { self?.finder.start() }
        }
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
        for child in [stage, review, compare, finale, tutorial, welcome, dust, stage.controls] as [UIView] where child.frame != view.bounds { child.frame = view.bounds }
        for child in [strata, duplicates] as [UIView] {
            // Beide können gerade zur Seite geschoben sein.
            child.bounds.size = view.bounds.size
            child.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        }
        modes.bounds.size = CGSize(width: view.bounds.width, height: modesHeight)
        modes.center = CGPoint(x: view.bounds.midX, y: modesHeight / 2)
        strata.topSpace = Double(modesHeight)
        duplicates.topSpace = modesHeight
        let bar = Theme.bandHeight(in: view.bounds.height) + view.safeAreaInsets.bottom
        pending.bounds.size = CGSize(width: view.bounds.width, height: bar)
        pending.center = CGPoint(x: view.bounds.midX, y: view.bounds.height - bar / 2)
        toast.maxWidth = view.bounds.width - 40
        toast.bottom = view.bounds.height - bar - 12
        layoutOffer()
        if screen == .launching, view.bounds.width > 0, view.window != nil { begin() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if screen == .launching { begin() }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        switch screen {
        case .launching, .home, .closing, .finale, .duplicates: return .darkContent
        case .welcome, .opening, .stage, .review, .compare, .tutorial: return .lightContent
        }
    }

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
        finder.libraryReloaded()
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
        // Bei einem einzigen Jahr gibt es nichts auszuwählen.
        if library.years.count == 1, unfolded == nil { unfolded = key(of: library.years[0]) }
        strata.show(makeRows(), animated: true, delay: 0.042)
        showModes(true)
        showPending(animated: true)
        offerTutorial()
    }

    private func showWelcome(_ mode: WelcomeView.Mode) {
        screen = .welcome
        modes.select(.swipe, animated: false)
        duplicates.isHidden = true
        strata.isHidden = false
        strata.transform = .identity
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
        finder.setPaused(false)
        wake()
        if screen == .welcome, library.access == .full || library.access == .limited { Task { await load() } }
    }

    func resignActive() {
        stage.setPaused(true)
        library.setPaused(true)
        finder.setPaused(true)
        library.ledger.save()
    }

    // MARK: Übersicht

    private func libraryUpdated() {
        updateModes()
        if screen == .home, !strata.isInTransition, !library.items.isEmpty, !strata.isEmpty { strata.show(makeRows(), animated: true) }
    }

    private func libraryChangedOutside() {
        if (screen == .home && !strata.isInTransition) || screen == .duplicates { Task { await reloadQuietly() } } else { needsReload = true }
    }

    private func reloadQuietly() async {
        needsReload = false
        await library.reload()
        finder.libraryReloaded()
        if library.items.isEmpty, library.access == .full, screen == .home || screen == .duplicates { showWelcome(.empty) }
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

    private func key(of year: Year) -> String { "jahr-\(year.number)" }

    /// `spine`: Farbe des Jahres, zu dem der Monat gehört
    private func cell(for stack: Stack, tally: Tally, color: UIColor, isInverse: Bool = false, isWide: Bool = true, spine: UIColor? = nil) -> StrataView.CellModel {
        let key = key(of: stack), total = tally.count, open = tally.open
        stacks[key] = stack
        let content = BandContent(label: stack.label, leading: progressText(tally), trailing: isWide ? Format.size(tally.bytes) : "", color: color, isInverse: isInverse,
                                  progress: Double(total - open) / Double(max(1, total)), isDone: open == 0, spine: spine)
        return .init(key: key, content: content, accessibilityLabel: "\(stack.name), \(spokenText(tally))")
    }

    private func progressText(_ tally: Tally) -> String {
        if tally.open == 0 { return "Sortiert" }
        return tally.open < tally.count ? "\(Format.integer(tally.open)) von \(Format.integer(tally.count)) offen" : Format.count(tally.count, videos: tally.videos)
    }

    private func spokenText(_ tally: Tally) -> String {
        let status = tally.open == 0 ? "sortiert" : (tally.open < tally.count ? "\(tally.open) offen" : "noch nichts sortiert")
        return "\(Format.count(tally.count, videos: tally.videos)), \(Format.size(tally.bytes)), \(status)"
    }

    /// Jahre untereinander. Ein Tipp klappt die Monate auf, ganz unten stehen die Extras.
    private func makeRows() -> [StrataView.RowModel] {
        let height = Double(view.bounds.height)
        var rows: [StrataView.RowModel] = []
        stacks = [:]
        if library.access == .limited {
            rows.append(.init(key: "mehr", height: 88, cells: [
                .init(key: "mehr", content: BandContent(label: "MEHR FOTOS", leading: "Lichtung sieht nur eine Auswahl", color: Theme.light),
                      accessibilityLabel: "Mehr Fotos freigeben"),
            ]))
        }

        let years = library.years, tallies = years.map(\.tally), largest = Double(max(1, tallies.map(\.bytes).max() ?? 1))
        for (year, tally) in zip(years, tallies) {
            let key = key(of: year), isOpen = unfolded == key, share = Double(tally.bytes) / largest
            let content = BandContent(label: String(year.number), leading: progressText(tally), trailing: Format.size(tally.bytes), color: year.color.uiColor,
                                      progress: Double(tally.count - tally.open) / Double(max(1, tally.count)), isDone: tally.open == 0,
                                      disclosure: isOpen ? .open : .closed)
            rows.append(.init(key: key, height: tally.open == 0 ? 72 : 82 + 54 * share.squareRoot(), cells: [
                .init(key: key, content: content, accessibilityLabel: "\(year.number), \(spokenText(tally)), \(isOpen ? "aufgeklappt" : "zugeklappt")"),
            ]))
            guard isOpen else { continue }
            let parts = year.months.map(\.items.tally), most = Double(max(1, parts.map(\.bytes).max() ?? 1))
            for (index, month) in year.months.enumerated() {
                let share = Double(parts[index].bytes) / most, color = Palette.shade(of: year.color, index: index, count: parts.count).uiColor
                rows.append(.init(key: self.key(of: month), height: parts[index].open == 0 ? 48 : 54 + 20 * share.squareRoot(),
                                  cells: [cell(for: month, tally: parts[index], color: color, spine: year.color.uiColor)]))
            }
        }
        if let undated = library.months.last, undated.kind == .undated {
            let tally = undated.items.tally
            rows.append(.init(key: key(of: undated), height: tally.open == 0 ? 66 : 84, cells: [cell(for: undated, tally: tally, color: Swatch(l: 0.88, c: 0.012, h: 85).uiColor)]))
        }

        let specials = library.specials, isOpen = unfolded == "extras"
        rows.append(.init(key: "extras", height: 84, cells: [
            .init(key: "extras", content: BandContent(label: "EXTRAS", leading: "Videos, Screenshots, große Dateien", color: Theme.ink, isInverse: true, disclosure: isOpen ? .open : .closed),
                  accessibilityLabel: "Extras: Videos, Screenshots, große Dateien, \(isOpen ? "aufgeklappt" : "zugeklappt")"),
        ]))
        if isOpen {
            for start in stride(from: 0, to: specials.count, by: 2) {
                let pair = specials[start..<min(start + 2, specials.count)]
                rows.append(.init(key: "paar-\(pair.map { key(of: $0) }.joined())", height: clamp(height * 0.105, 84, 96),
                                  cells: pair.map { cell(for: $0, tally: $0.items.tally, color: Theme.ink, isInverse: true, isWide: pair.count == 1) }))
            }
            rows.append(.init(key: "hilfe", height: 76, cells: [
                .init(key: "hilfe", content: BandContent(label: "SO GEHT’S", leading: "Kurze Einführung", color: Theme.ink, isInverse: true), accessibilityLabel: "So geht’s, kurze Einführung"),
            ]))
        }
        let freed = library.ledger.state
        if freed.freedCount > 0 {
            let parts = Format.sizeParts(freed.freedBytes)
            rows.append(.init(key: "bisher", height: 116, cells: [
                .init(key: "bisher", content: BandContent(label: "\(parts.value) \(parts.unit)", leading: "Bisher leichter",
                                                          trailing: "\(Format.integer(freed.freedCount)) losgelassen", color: Theme.paper),
                      accessibilityLabel: "Bisher \(parts.value) \(parts.unit) leichter", isSelectable: false),
            ]))
        }
        return rows
    }

    // MARK: Zwei Arbeitsweisen

    private func updateModes() {
        let tally = library.items.tally
        modes.swipe.detail = tally.count == 0 ? "" : Format.count(tally.count, videos: tally.videos)
        modes.swipe.accessibilityValue = "\(Format.count(tally.count, videos: tally.videos)), \(Format.size(tally.bytes))"
        switch finder.phase {
        case .idle: modes.duplicates.detail = "Ähnliche Fotos"
        case .searching(let done, let total):
            modes.duplicates.detail = finder.groups.isEmpty || done * 2 < total ? "Suche \(min(99, done * 100 / max(1, total))) %" : groupText
        case .finished: modes.duplicates.detail = finder.groups.isEmpty ? "Keine gefunden" : groupText
        }
    }

    private var groupText: String { finder.groups.count == 1 ? "1 Gruppe" : "\(Format.integer(finder.groups.count)) Gruppen" }

    private func showModes(_ isShown: Bool) {
        let goal = isShown ? CGAffineTransform.identity : CGAffineTransform(translationX: 0, y: -modes.bounds.height)
        guard modes.transform != goal else { return }
        UIView.animate(springDuration: 0.5, bounce: 0, options: .allowUserInteraction) { self.modes.transform = goal }
    }

    private func select(_ mode: Mode) {
        switch (mode, screen) {
        case (.duplicates, .home) where !strata.isInTransition:
            haptics.tap()
            dismissOffer()
            screen = .duplicates
            finder.arrange()
            finder.start()
            duplicates.refresh(animated: false)
            slide(to: .duplicates)
        case (.swipe, .duplicates) where !isDeleting:
            haptics.tap()
            strata.isHidden = false
            strata.show(makeRows(), animated: false)
            screen = .home
            slide(to: .swipe)
        case (.swipe, .home): strata.scrollToTop()
        case (.duplicates, .duplicates): duplicates.scrollToTop()
        default: return
        }
        modes.select(mode, animated: true)
        showPending(animated: true)
    }

    /// Schiebt die beiden Ansichten nebeneinander her.
    private func slide(to mode: Mode) {
        let width = view.bounds.width, isLeft = mode == .swipe
        let incoming: UIView = isLeft ? strata : duplicates, outgoing: UIView = isLeft ? duplicates : strata
        incoming.isHidden = false
        incoming.layer.removeAllAnimations()
        if Motion.isReduced {
            incoming.transform = .identity
            incoming.alpha = 0
        } else {
            incoming.alpha = 1
            incoming.transform = CGAffineTransform(translationX: isLeft ? -width : width, y: 0)
        }
        UIView.animate(springDuration: 0.48, bounce: 0.06, options: .allowUserInteraction) {
            incoming.transform = .identity
            incoming.alpha = 1
            if !Motion.isReduced { outgoing.transform = CGAffineTransform(translationX: isLeft ? width : -width, y: 0) }
        } completion: { _ in
            // Wer schnell hin und her tippt, sieht trotzdem am Ende die richtige Ansicht.
            let isHome = self.modes.mode == .swipe
            self.duplicates.isHidden = isHome
            self.strata.isHidden = !isHome
        }
    }

    // MARK: Einführung

    private func offerTutorial() {
        guard offer == nil, screen == .home, !UserDefaults.standard.bool(forKey: "einfuehrungGezeigt") else { return }
        let offer = TutorialOffer()
        offer.onAnswer = { [weak self] isWanted in
            self?.haptics.tap()
            self?.dismissOffer()
            if isWanted { self?.showTutorial() }
        }
        view.insertSubview(offer, belowSubview: stage)
        self.offer = offer
        layoutOffer()
        offer.transform = CGAffineTransform(translationX: 0, y: 260)
        UIView.animate(springDuration: 0.6, bounce: 0.22, delay: 0.9, options: .allowUserInteraction) { offer.transform = .identity }
    }

    private func layoutOffer() {
        guard let offer else { return }
        let bottom = pending.isHidden || library.marked.isEmpty ? view.safeAreaInsets.bottom + 8 : pending.bounds.height + 12
        offer.bounds.size = CGSize(width: min(440, view.bounds.width - 24), height: TutorialOffer.height)
        offer.center = CGPoint(x: view.bounds.midX, y: view.bounds.height - bottom - TutorialOffer.height / 2)
    }

    /// Das Angebot kommt nur einmal, egal wie jemand darauf reagiert.
    private func dismissOffer() {
        guard let offer else { return }
        self.offer = nil
        UserDefaults.standard.set(true, forKey: "einfuehrungGezeigt")
        UIView.animate(springDuration: 0.4, bounce: 0, options: .allowUserInteraction) {
            offer.transform = CGAffineTransform(translationX: 0, y: 260)
        } completion: { _ in offer.removeFromSuperview() }
    }

    private func showTutorial() {
        guard screen == .home else { return }
        screen = .tutorial
        tutorial.isHidden = false
        tutorial.alpha = 0
        tutorial.start(renderer: dust.renderer, now: CACurrentMediaTime())
        UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction) { self.tutorial.alpha = 1 }
    }

    private func leaveTutorial() {
        guard screen == .tutorial else { return }
        // Wer hier geübt hat, braucht auf der Bühne keine Vorführung mehr.
        UserDefaults.standard.set(true, forKey: "demoGezeigt")
        tutorial.stop()
        dust.clear()
        screen = .home
        strata.show(makeRows(), animated: true)
        UIView.animate(withDuration: 0.3, delay: 0, options: .allowUserInteraction) { self.tutorial.alpha = 0 } completion: { _ in
            self.tutorial.isHidden = self.screen != .tutorial
        }
        if needsReload { Task { await reloadQuietly() } }
    }

    // MARK: Doppelte

    /// Während der Suche ändert sich der Stand oft. Gezeichnet wird er höchstens dreimal pro Sekunde.
    private func duplicatesChanged() {
        guard !isDuplicatesRefreshScheduled else { return }
        isDuplicatesRefreshScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.33) { [weak self] in
            guard let self else { return }
            self.isDuplicatesRefreshScheduled = false
            self.updateModes()
            if self.screen == .duplicates || self.screen == .compare { self.duplicates.refresh(animated: true) }
            if self.screen == .compare { self.compare.refresh() }
        }
    }

    private func openCompare(_ id: String, _ item: PhotoItem) {
        guard screen == .duplicates, !isDeleting, let group = finder.groups.first(where: { $0.id == id }) else { return }
        haptics.tap()
        haptics.prepare()
        screen = .compare
        compare.isHidden = false
        let source = duplicates.tile(of: item, in: id)
        compare.show(group, item: item, from: source.map { (frame: duplicates.convert($0.frame, to: view), image: $0.image) })
    }

    private func closeCompare(completion: (() -> Void)? = nil) {
        guard screen == .compare, !isDeleting else { return }
        screen = .duplicates
        duplicates.refresh(animated: false)
        duplicates.layoutIfNeeded()
        compare.close { [weak self] item in
            guard let self, let group = self.finder.groups.first(where: { $0.items.contains { $0.key == item.key } }),
                  let own = group.items.first(where: { $0.key == item.key }), let tile = self.duplicates.tile(of: own, in: group.id) else { return nil }
            return self.duplicates.convert(tile.frame, to: self.view)
        } completion: { [weak self] in
            guard let self else { return }
            self.compare.isHidden = self.screen != .compare
            completion?()
            if completion == nil, self.needsReload { Task { await self.reloadQuietly() } }
        }
    }

    private func keepAll(_ id: String) {
        guard !isDeleting else { return }
        haptics.stay()
        finder.separate(id)
        duplicates.refresh(animated: true)
        updateModes()
        toast.show("Alle bleiben")
    }

    /// Löscht die überflüssigen Fotos einer Gruppe, ohne `id` die aller Gruppen. iOS fragt vorher nach.
    private func deleteDuplicates(of id: String?) {
        guard screen == .duplicates || screen == .compare, !isDeleting else { return }
        let doomed = id == nil ? finder.doomed : finder.groups.first { $0.id == id }?.doomed ?? []
        guard !doomed.isEmpty else { return }
        isDeleting = true
        let tiles = id == nil ? duplicates.visibleTiles() : []
        Task {
            let grids = await library.pixelGrids(for: tiles.map(\.item), columns: 24, rows: 24)
            let result = await library.delete(doomed)
            isDeleting = false
            switch result {
            case .cancelled: break
            case .failed(let message): showFailure(message)
            case .deleted(let deleted):
                library.regroup()
                if let id { crumble(id, deleted) } else {
                    finder.removed(deleted)
                    duplicates.refresh(animated: false)
                    showFinale(deleted, tiles: tiles.map { FinaleView.Tile(item: $0.item, frame: duplicates.convert($0.frame, to: view)) }, grids: grids)
                }
            }
        }
    }

    /// Eine einzelne Gruppe ist aufgeräumt: Ihre überflüssigen Fotos zerfallen in der Liste, dann rücken die anderen nach.
    private func crumble(_ id: String, _ deleted: [PhotoItem]) {
        let finish = { [weak self] in
            guard let self else { return }
            self.haptics.crumble()
            self.duplicates.dissolve(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.isReduced ? 0.1 : 0.6)) {
                self.finder.removed(deleted)
                if self.screen == .duplicates { self.duplicates.refresh(animated: true) }
                self.updateModes()
                self.toast.show("\(Format.count(deleted)) weg, \(Format.size(deleted.totalBytes)) leichter")
            }
        }
        if screen == .compare { closeCompare(completion: finish) } else { finish() }
    }

    private func showFailure(_ message: String) {
        let alert = UIAlertController(title: "Löschen hat nicht geklappt", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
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
            self.layoutOffer()
        } completion: { finished in
            if finished, !isVisible { self.pending.isHidden = true }
        }
    }

    private func arriveHome() {
        screen = .home
        openKey = nil
        showPending(animated: true)
        finder.arrange()
        if needsReload { Task { await reloadQuietly() } }
    }

    private func select(_ key: String) {
        guard screen == .home else { return }
        if key == "mehr" { return offerMorePhotos() }
        if key == "hilfe" { return showTutorial() }
        if key == "extras" || key.hasPrefix("jahr-") { return unfold(key) }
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

    /// Klappt ein Jahr auf und das bisher offene zu. Ein zweiter Tipp schließt es wieder.
    private func unfold(_ key: String) {
        haptics.tap()
        unfolded = unfolded == key ? nil : key
        let rows = makeRows()
        strata.show(rows, animated: true)
        guard unfolded == key, let index = rows.firstIndex(where: { $0.key == key }) else { return }
        let inner = key == "extras" ? (library.specials.count + 1) / 2 + 1 : library.years.first { self.key(of: $0) == key }?.months.count ?? 0
        strata.reveal(key, andNext: min(inner, rows.count - index - 1))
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
        dismissOffer()
        showPending(animated: true)
        showModes(false)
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
            self.showModes(true)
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
        showModes(true)
        showPending(animated: true)
        finder.arrange()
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
            case .failed(let message): showFailure(message)
            case .deleted(let deleted):
                library.regroup()
                finder.removed(deleted)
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
            if self.modes.mode == .duplicates {
                self.screen = .duplicates
                self.duplicates.scrollToTop()
                self.duplicates.refresh(animated: false)
                if self.needsReload { Task { await self.reloadQuietly() } }
                return
            }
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
        case .review, .duplicates, .compare:
            // Hier bewegt sich alles über Core Animation.
            if now - quietSince > 1 { link.isPaused = true }
        case .finale: finale.tick(beat, into: dust)
        case .tutorial: tutorial.tick(beat, into: dust)
        case .welcome: welcome.tick(beat, into: dust)
        }
        let calm = screen == .stage && stage.isCalm
        if calm != isCalm {
            isCalm = calm
            link.preferredFrameRateRange = calm ? Self.calm : Self.lively
        }
    }
}

/// Kurze Meldung über dem unteren Balken
private final class ToastLabel: UIView {
    var maxWidth: CGFloat = 300
    var bottom: CGFloat = 600
    private let label = UILabel()
    private var generation = 0
    private static var lowered: CGAffineTransform { Motion.isReduced ? .identity : CGAffineTransform(translationX: 0, y: 24).scaledBy(x: 0.9, y: 0.9) }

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
        center = CGPoint(x: host.bounds.midX, y: bottom - bounds.height / 2)
        label.frame = bounds.insetBy(dx: 18, dy: 11)
        layer.cornerRadius = bounds.height / 2
        if isHidden {
            isHidden = false
            alpha = 0
            transform = Self.lowered
        }
        UIView.animate(springDuration: 0.5, bounce: Motion.isReduced ? 0 : 0.25) {
            self.alpha = 1
            self.transform = .identity
        }
        UIAccessibility.post(notification: .announcement, argument: text)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            guard let self, self.generation == current else { return }
            UIView.animate(springDuration: 0.4, bounce: 0) {
                self.alpha = 0
                self.transform = Self.lowered
            } completion: { _ in
                if self.generation == current { self.isHidden = true }
            }
        }
    }
}
