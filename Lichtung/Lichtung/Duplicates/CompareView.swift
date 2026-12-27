import UIKit

/// Eine Gruppe in groß: blättern, hineinzoomen und entscheiden, was bleibt.
/// Ist ein Foto vergrößert, zeigt das nächste dieselbe Stelle. So lassen sich Gesichter und Schärfe direkt vergleichen.
final class CompareView: UIView {
    var onClose: (() -> Void)?
    var onDelete: ((_ group: String) -> Void)?

    private let library: PhotoLibrary
    private let finder: DuplicateFinder
    private let haptics: Haptics
    private var items: [PhotoItem] = []
    private var index = 0
    /// Ausschnitt, der beim Blättern erhalten bleibt
    private var look = ZoomLook()
    private var isClosing = false

    private let backdrop = UIView()
    private let pagerLayout = UICollectionViewFlowLayout()
    private let pager: UICollectionView
    private let stripLayout = UICollectionViewFlowLayout()
    private let strip: UICollectionView
    private let hero = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let infoLabel = UILabel()
    private let backButton = UIButton(type: .system)
    private let keepButton = UIButton(type: .system)
    private let dropButton = UIButton(type: .system)
    private let onlyButton = UIButton(type: .system)
    private let deleteButton = BandButton(title: "LÖSCHEN", color: Theme.gone)
    private var controls: [UIView] { [titleLabel, subtitleLabel, infoLabel, backButton, keepButton, dropButton, onlyButton, strip] }

    init(library: PhotoLibrary, finder: DuplicateFinder, haptics: Haptics) {
        self.library = library
        self.finder = finder
        self.haptics = haptics
        pagerLayout.scrollDirection = .horizontal
        pagerLayout.minimumLineSpacing = 0
        pagerLayout.minimumInteritemSpacing = 0
        stripLayout.scrollDirection = .horizontal
        stripLayout.minimumLineSpacing = 6
        stripLayout.itemSize = CGSize(width: 50, height: 62)
        pager = UICollectionView(frame: .zero, collectionViewLayout: pagerLayout)
        strip = UICollectionView(frame: .zero, collectionViewLayout: stripLayout)
        super.init(frame: .zero)
        clipsToBounds = true
        backdrop.backgroundColor = Theme.ink
        addSubview(backdrop)

        for view in [pager, strip] {
            view.backgroundColor = nil
            view.showsHorizontalScrollIndicator = false
            view.showsVerticalScrollIndicator = false
            view.contentInsetAdjustmentBehavior = .never
            view.dataSource = self
            view.delegate = self
            addSubview(view)
        }
        pager.isPagingEnabled = true
        pager.register(ZoomCell.self, forCellWithReuseIdentifier: "gross")
        strip.register(ThumbCell.self, forCellWithReuseIdentifier: "klein")
        hero.contentMode = .scaleAspectFill
        hero.clipsToBounds = true
        hero.isHidden = true
        addSubview(hero)

        titleLabel.font = Theme.text(16, .semibold)
        subtitleLabel.font = Theme.text(13)
        infoLabel.font = Theme.text(14, max: 17)
        for label in [titleLabel, subtitleLabel, infoLabel] {
            label.textColor = .white
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            addSubview(label)
        }
        subtitleLabel.alpha = 0.74
        infoLabel.accessibilityIdentifier = "vergleich-info"

        RoundButton.style(backButton, symbol: "chevron.left", label: "Zurück", identifier: "vergleich-zurueck")
        keepButton.accessibilityIdentifier = "vergleich-bleibt"
        dropButton.accessibilityIdentifier = "vergleich-weg"
        onlyButton.accessibilityIdentifier = "vergleich-nur-dieses"
        backButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        keepButton.addAction(UIAction { [weak self] _ in self?.setKept(true) }, for: .touchUpInside)
        dropButton.addAction(UIAction { [weak self] _ in self?.setKept(false) }, for: .touchUpInside)
        onlyButton.addAction(UIAction { [weak self] _ in self?.keepOnly() }, for: .touchUpInside)
        for button in [backButton, keepButton, dropButton, onlyButton] { addSubview(button) }

        deleteButton.leading = "Dieses Motiv aufräumen"
        deleteButton.accessibilityIdentifier = "vergleich-loeschen"
        deleteButton.addAction(UIAction { [weak self] _ in
            guard let self, let group = self.group else { return }
            self.onDelete?(group.id)
        }, for: .touchUpInside)
        addSubview(deleteButton)

        let pull = UIPanGestureRecognizer(target: self, action: #selector(pulled(_:)))
        pull.delegate = self
        pager.addGestureRecognizer(pull)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Die Gruppe kann während der Suche wachsen. Gefunden wird sie über ihre Fotos.
    private var group: DuplicateGroup? {
        guard let key = items.first?.key else { return nil }
        return finder.groups.first { $0.items.contains { $0.key == key } }
    }

    private var current: PhotoItem? { items.indices.contains(index) ? items[index] : nil }

    private func isKept(_ item: PhotoItem, in group: DuplicateGroup?) -> Bool { group?.kept.contains { $0.key == item.key } ?? true }

    // MARK: Aufbau

    private var barHeight: CGFloat { Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdrop.frame = bounds
        let top = safeAreaInsets.top + 6, margin: CGFloat = 14, width = bounds.width - 2 * margin
        backButton.frame = CGRect(x: 10, y: top, width: 46, height: 46)
        let title = titleLabel.font.lineHeight, subtitle = subtitleLabel.font.lineHeight, y = top + (46 - title - subtitle - 1) / 2
        titleLabel.frame = CGRect(x: 64, y: y, width: bounds.width - 128, height: title)
        subtitleLabel.frame = CGRect(x: 64, y: y + title + 1, width: bounds.width - 128, height: subtitle)

        deleteButton.bounds.size = CGSize(width: bounds.width, height: barHeight)
        deleteButton.center = CGPoint(x: bounds.midX, y: bounds.height - barHeight / 2)
        strip.frame = CGRect(x: 0, y: bounds.height - barHeight - 14 - 62, width: bounds.width, height: 62)
        let rowY = strip.frame.minY - 12 - 46, gap: CGFloat = 6
        let keep = (width * 0.28).rounded(), drop = (width * 0.23).rounded()
        keepButton.frame = CGRect(x: margin, y: rowY, width: keep, height: 46)
        dropButton.frame = CGRect(x: margin + keep + gap, y: rowY, width: drop, height: 46)
        onlyButton.frame = CGRect(x: dropButton.frame.maxX + gap, y: rowY, width: width - keep - drop - 2 * gap, height: 46)
        infoLabel.frame = CGRect(x: margin, y: rowY - 10 - infoLabel.font.lineHeight, width: width, height: infoLabel.font.lineHeight)

        let area = CGRect(x: 0, y: top + 56, width: bounds.width, height: max(80, infoLabel.frame.minY - 10 - top - 56))
        if pager.frame != area {
            pager.frame = area
            pagerLayout.itemSize = area.size
            pagerLayout.invalidateLayout()
            pager.layoutIfNeeded()
            pager.contentOffset = CGPoint(x: CGFloat(index) * area.width, y: 0)
        }
        centerStrip()
    }

    /// Kleine Bilder stehen in der Mitte, solange alle nebeneinander passen.
    private func centerStrip() {
        let width = CGFloat(items.count) * 56 - 6, side = max(14, (bounds.width - width) / 2)
        let inset = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        if strip.contentInset != inset { strip.contentInset = inset }
    }

    /// Lage eines Fotos, das ganz zu sehen ist
    private func place(_ item: PhotoItem) -> CGRect {
        let area = pager.frame, scale = min(area.width / CGFloat(item.width), area.height / CGFloat(item.height))
        let size = CGSize(width: CGFloat(item.width) * scale, height: CGFloat(item.height) * scale)
        return CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: Auftritt und Abgang

    func show(_ group: DuplicateGroup, item: PhotoItem, from source: (frame: CGRect, image: UIImage?)?) {
        items = group.items
        index = items.firstIndex { $0.key == item.key } ?? 0
        look = ZoomLook()
        isClosing = false
        setNeedsLayout()
        layoutIfNeeded()
        pager.reloadData()
        strip.reloadData()
        pager.layoutIfNeeded()
        pager.contentOffset = CGPoint(x: CGFloat(index) * pager.bounds.width, y: 0)
        strip.layoutIfNeeded()
        update(animated: false)
        scrollStrip(animated: false)

        let goal = items.isEmpty ? .zero : place(items[index])
        backdrop.alpha = 0
        pager.transform = .identity
        for view in controls { view.alpha = 0 }
        deleteButton.transform = CGAffineTransform(translationX: 0, y: barHeight)
        if let source, let image = source.image, !Motion.isReduced {
            hero.image = image
            hero.frame = source.frame
            hero.isHidden = false
            pager.alpha = 0
        } else {
            hero.isHidden = true
            pager.alpha = 0
            UIView.animate(withDuration: 0.25) { self.pager.alpha = 1 }
        }
        UIView.animate(withDuration: 0.28, delay: 0, options: .allowUserInteraction) {
            self.backdrop.alpha = 1
            for view in self.controls { view.alpha = view === self.subtitleLabel ? 0.74 : 1 }
        }
        UIView.animate(springDuration: 0.5, bounce: 0.16, options: .allowUserInteraction) {
            self.hero.frame = goal
        } completion: { _ in
            guard !self.isClosing else { return }
            self.pager.alpha = 1
            self.hero.isHidden = true
        }
        updateDelete(animated: true)
        UIAccessibility.post(notification: .screenChanged, argument: titleLabel)
    }

    /// Lässt das aktuelle Foto an seinen Platz in der Liste zurückfliegen.
    func close(to target: (PhotoItem) -> CGRect?, completion: @escaping () -> Void) {
        guard !isClosing else { return }
        isClosing = true
        let cell = pager.cellForItem(at: IndexPath(item: index, section: 0)) as? ZoomCell
        let goal = current.flatMap(target)
        if let goal, let cell, let image = cell.photo.image, !Motion.isReduced {
            hero.image = image
            hero.frame = cell.photo.convert(cell.photo.bounds, to: self)
            hero.isHidden = false
            pager.alpha = 0
            UIView.animate(springDuration: 0.42, bounce: 0.08) { self.hero.frame = goal }
        } else {
            UIView.animate(withDuration: 0.25) { self.pager.alpha = 0 }
        }
        UIView.animate(withDuration: 0.3) {
            self.backdrop.alpha = 0
            for view in self.controls { view.alpha = 0 }
            self.deleteButton.transform = CGAffineTransform(translationX: 0, y: self.barHeight)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            self.hero.isHidden = true
            self.hero.image = nil
            self.items = []
            self.pager.reloadData()
            self.strip.reloadData()
            completion()
        }
    }

    // MARK: Stand

    private func update(animated: Bool) {
        guard let current else { return }
        let group = group, isKept = isKept(current, in: group)
        titleLabel.text = "\(index + 1) von \(items.count)"
        subtitleLabel.text = Format.moment(current.date)

        let text = NSMutableAttributedString()
        if let group, group.best.key == current.key {
            text.append(NSAttributedString(string: group.reason == .equal ? "Vorschlag" : "Vorschlag, \(group.reason.text)",
                                           attributes: [.foregroundColor: Theme.light, .font: Theme.text(14, .semibold, max: 17)]))
            text.append(NSAttributedString(string: "   "))
        }
        text.append(NSAttributedString(string: "\(Format.megapixels(current)), \(Format.size(current.bytes))", attributes: [.foregroundColor: UIColor.white.withAlphaComponent(0.74)]))
        infoLabel.attributedText = text

        let quiet = UIColor.white.withAlphaComponent(0.13)
        style(keepButton, "Bleibt", symbol: "checkmark", color: isKept ? Theme.light : quiet, text: isKept ? Theme.ink : .white, isOn: isKept)
        style(dropButton, "Weg", symbol: nil, color: isKept ? quiet : Theme.gone, text: isKept ? .white : Theme.ink, isOn: !isKept)
        let isOnly = isKept && group?.kept.count == 1
        style(onlyButton, "Nur dieses behalten", symbol: nil, color: quiet, text: .white.withAlphaComponent(isOnly ? 0.45 : 1), isOn: false)
        // Kein `isEnabled`: iOS würde die Beschriftung fast unsichtbar machen.
        onlyButton.isUserInteractionEnabled = !isOnly
        if isOnly { onlyButton.accessibilityTraits.insert(.notEnabled) }
        for case let cell as ThumbCell in strip.visibleCells { refresh(cell, animated: animated) }
        updateDelete(animated: animated)
    }

    private func style(_ button: UIButton, _ title: String, symbol: String?, color: UIColor, text: UIColor, isOn: Bool) {
        var style = UIButton.Configuration.filled()
        style.baseBackgroundColor = color
        style.baseForegroundColor = text
        style.background.cornerRadius = 15
        style.cornerStyle = .fixed
        style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        style.titleLineBreakMode = .byTruncatingTail
        style.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .semibold)]))
        if let symbol, isOn {
            style.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))
            style.imagePadding = 5
        }
        button.configuration = style
        button.accessibilityLabel = title
        button.accessibilityTraits = isOn ? [.button, .selected] : .button
    }

    private func updateDelete(animated: Bool) {
        guard !isClosing else { return }
        let doomed = group?.doomed ?? []
        if !doomed.isEmpty {
            deleteButton.title = "\(Format.integer(doomed.count)) LÖSCHEN"
            deleteButton.trailing = Format.size(doomed.totalBytes)
            deleteButton.accessibilityLabel = "\(Format.count(doomed.count)) löschen"
        }
        let goal = doomed.isEmpty ? CGAffineTransform(translationX: 0, y: barHeight) : .identity
        guard animated else { return }
        UIView.animate(springDuration: 0.5, bounce: 0.18, options: .allowUserInteraction) { self.deleteButton.transform = goal }
    }

    /// Übernimmt den Stand der Suche, auch wenn die Mediathek inzwischen neu gelesen wurde.
    func refresh() {
        guard !isClosing, !items.isEmpty else { return }
        if let group {
            let fresh = Dictionary(group.items.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
            items = items.map { fresh[$0.key] ?? $0 }
        }
        update(animated: true)
    }

    private func setKept(_ isKept: Bool) {
        guard let current, let group, self.isKept(current, in: group) != isKept else { return }
        if isKept { haptics.stay() } else { haptics.crumble() }
        finder.setKept(isKept, current, in: group.id)
        update(animated: true)
    }

    private func keepOnly() {
        guard let current, let group else { return }
        haptics.stay()
        finder.keepOnly(current, in: group.id)
        update(animated: true)
    }

    private func refresh(_ cell: ThumbCell, animated: Bool) {
        guard let item = cell.item else { return }
        cell.setState(isKept: isKept(item, in: group), isCurrent: item.key == current?.key, animated: animated)
    }

    private func scrollStrip(animated: Bool) {
        guard items.indices.contains(index) else { return }
        strip.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: animated && !Motion.isReduced)
    }

    private func go(to page: Int) {
        guard items.indices.contains(page), page != index else { return }
        // Vergrößert wechselt das Bild sofort. So springt jeder Unterschied ins Auge.
        let isSmooth = !look.isZoomed && abs(page - index) == 1 && !Motion.isReduced
        pager.setContentOffset(CGPoint(x: CGFloat(page) * pager.bounds.width, y: 0), animated: isSmooth)
        if !isSmooth { pager.layoutIfNeeded() }
    }

    // MARK: Nach unten ziehen schließt

    @objc private func pulled(_ gesture: UIPanGestureRecognizer) {
        let move = gesture.translation(in: self), amount = clamp(Double(move.y) / 320)
        switch gesture.state {
        case .changed:
            pager.transform = CGAffineTransform(translationX: move.x * 0.6, y: move.y).scaledBy(x: 1 - 0.18 * amount, y: 1 - 0.18 * amount)
            backdrop.alpha = 1 - 0.6 * amount
        case .ended, .cancelled:
            if gesture.state == .ended, move.y > 90 || gesture.velocity(in: self).y > 700 {
                onClose?()
                return
            }
            UIView.animate(springDuration: 0.4, bounce: 0.2, options: .allowUserInteraction) {
                self.pager.transform = .identity
                self.backdrop.alpha = 1
            }
        default: break
        }
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer, pan.view === pager else { return super.gestureRecognizerShouldBegin(gesture) }
        let speed = pan.velocity(in: self)
        return !look.isZoomed && !isClosing && speed.y > abs(speed.x) * 1.3
    }

    override func accessibilityPerformEscape() -> Bool {
        onClose?()
        return true
    }

    override var accessibilityViewIsModal: Bool {
        get { true }
        set {}
    }
}

extension CompareView: UIGestureRecognizerDelegate {}

extension CompareView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let item = items[path.item], scale = traitCollection.displayScale
        if collectionView === strip {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "klein", for: path) as! ThumbCell
            cell.onReuse = { [weak self] in self?.library.cancel($0) }
            cell.item = item
            cell.accessibilityIdentifier = "vergleich-klein-\(path.item)"
            refresh(cell, animated: false)
            cell.request = library.image(for: item, pixels: CGSize(width: 62 * scale, height: 62 * scale), fill: true) { [weak cell] image, _ in
                if cell?.item === item { cell?.photo.image = image }
            }
            return cell
        }
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "gross", for: path) as! ZoomCell
        cell.onReuse = { [weak self] in self?.library.cancel($0) }
        cell.item = item
        cell.accessibilityIdentifier = "vergleich-foto-\(path.item)"
        cell.onLook = { [weak self, weak cell] look in
            guard let self, let item = cell?.item, item.key == self.current?.key else { return }
            self.look = look
        }
        let size = place(item).size, factor = scale * 2.2
        let pixels = CGSize(width: min(4096, size.width * factor), height: min(4096, size.height * factor))
        cell.request = library.image(for: item, pixels: pixels, fill: false) { [weak cell] image, _ in
            if cell?.item === item { cell?.photo.image = image }
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        guard let cell = cell as? ZoomCell else { return }
        cell.layoutIfNeeded()
        cell.apply(look)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        guard collectionView === strip else { return }
        haptics.tap()
        go(to: path.item)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === pager, pager.bounds.width > 0, !items.isEmpty, !isClosing else { return }
        let page = min(items.count - 1, max(0, Int((pager.contentOffset.x / pager.bounds.width).rounded())))
        guard page != index else { return }
        index = page
        update(animated: true)
        scrollStrip(animated: true)
    }
}

/// Vergrößerung und die Stelle des Fotos, die in der Mitte steht (0 bis 1)
struct ZoomLook {
    var scale: CGFloat = 1
    var focus = CGPoint(x: 0.5, y: 0.5)
    var isZoomed: Bool { scale > 1.02 }
}

/// Ein Foto in groß, mit zwei Fingern oder Doppeltipp vergrößerbar
private final class ZoomCell: UICollectionViewCell, UIScrollViewDelegate {
    let photo = UIImageView()
    var item: PhotoItem? { didSet { fit() } }
    var request: Int32?
    var onReuse: ((Int32) -> Void)?
    var onLook: ((ZoomLook) -> Void)?
    private let scroll = UIScrollView()
    private var isApplying = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroll.delegate = self
        scroll.maximumZoomScale = 6
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        photo.contentMode = .scaleAspectFit
        photo.backgroundColor = UIColor(white: 0.5, alpha: 0.12)
        scroll.addSubview(photo)
        contentView.addSubview(scroll)
        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if scroll.frame != contentView.bounds {
            scroll.frame = contentView.bounds
            fit()
        }
    }

    private func fit() {
        guard let item, scroll.bounds.width > 0 else { return }
        accessibilityLabel = "Foto vom \(Format.moment(item.date))"
        isApplying = true
        scroll.zoomScale = 1
        let scale = min(scroll.bounds.width / CGFloat(item.width), scroll.bounds.height / CGFloat(item.height))
        photo.frame = CGRect(x: 0, y: 0, width: CGFloat(item.width) * scale, height: CGFloat(item.height) * scale)
        scroll.contentSize = photo.frame.size
        center()
        scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
        isApplying = false
    }

    private func center() {
        let x = max(0, (scroll.bounds.width - scroll.contentSize.width) / 2), y = max(0, (scroll.bounds.height - scroll.contentSize.height) / 2)
        scroll.contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func apply(_ look: ZoomLook) {
        isApplying = true
        defer { isApplying = false }
        scroll.zoomScale = look.scale
        center()
        let size = scroll.contentSize, bounds = scroll.bounds.size, inset = scroll.contentInset
        func offset(_ focus: CGFloat, _ length: CGFloat, _ window: CGFloat, _ edge: CGFloat) -> CGFloat {
            edge > 0 ? -edge : min(max(0, length - window), max(0, focus * length - window / 2))
        }
        scroll.contentOffset = CGPoint(x: offset(look.focus.x, size.width, bounds.width, inset.left), y: offset(look.focus.y, size.height, bounds.height, inset.top))
    }

    private func report() {
        guard !isApplying, scroll.contentSize.width > 0, scroll.contentSize.height > 0 else { return }
        onLook?(ZoomLook(scale: scroll.zoomScale, focus: CGPoint(x: (scroll.contentOffset.x + scroll.bounds.width / 2) / scroll.contentSize.width,
                                                                 y: (scroll.contentOffset.y + scroll.bounds.height / 2) / scroll.contentSize.height)))
    }

    @objc private func doubleTapped(_ gesture: UITapGestureRecognizer) {
        if scroll.zoomScale > 1.02 { return scroll.setZoomScale(1, animated: true) }
        let point = gesture.location(in: photo), size = CGSize(width: scroll.bounds.width / 2.8, height: scroll.bounds.height / 2.8)
        scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        center()
        report()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { report() }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let request { onReuse?(request) }
        request = nil
        onLook = nil
        photo.image = nil
        item = nil
    }
}

/// Kleines Bild in der Leiste, mit Zeichen für „bleibt“ oder „weg“
private final class ThumbCell: UICollectionViewCell {
    let photo = UIImageView()
    var item: PhotoItem?
    var request: Int32?
    var onReuse: ((Int32) -> Void)?
    private let sign = UIImageView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = 10
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        contentView.layer.borderColor = UIColor.white.cgColor
        photo.contentMode = .scaleAspectFill
        photo.backgroundColor = UIColor(white: 0.5, alpha: 0.25)
        contentView.addSubview(photo)
        sign.contentMode = .center
        sign.tintColor = Theme.ink
        sign.layer.cornerRadius = 9
        sign.clipsToBounds = true
        contentView.addSubview(sign)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        photo.frame = contentView.bounds
        sign.frame = CGRect(x: bounds.width - 22, y: bounds.height - 22, width: 18, height: 18)
    }

    func setState(isKept: Bool, isCurrent: Bool, animated: Bool) {
        accessibilityLabel = item.map { "Foto vom \(Format.moment($0.date))" }
        accessibilityValue = isKept ? "bleibt" : "wird gelöscht"
        sign.image = UIImage(systemName: isKept ? "checkmark" : "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .heavy))
        let changes = {
            self.sign.backgroundColor = isKept ? Theme.light : Theme.gone
            self.photo.alpha = isKept ? 1 : 0.45
            self.contentView.layer.borderWidth = isCurrent ? 2.5 : 0
            self.contentView.transform = isCurrent ? .identity : CGAffineTransform(scaleX: 0.88, y: 0.88)
        }
        if animated { UIView.animate(springDuration: 0.35, bounce: 0.3, options: .allowUserInteraction, animations: changes) } else { changes() }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let request { onReuse?(request) }
        request = nil
        item = nil
        photo.image = nil
    }
}
