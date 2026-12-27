import UIKit

/// Alle Gruppen doppelter Fotos untereinander. Jede lässt sich einzeln aufräumen, ganz unten geht es auf einen Schlag.
final class DuplicatesView: UIView {
    var onOpen: ((_ group: String, _ item: PhotoItem) -> Void)?
    var onDelete: ((_ group: String) -> Void)?
    var onDeleteAll: (() -> Void)?
    var onSeparate: ((_ group: String) -> Void)?

    /// Platz für die Knöpfe am oberen Rand
    var topSpace: CGFloat = 0 { didSet { if topSpace != oldValue { setNeedsLayout() } } }

    private enum Row: Hashable {
        case summary
        case group(String)
    }

    private let library: PhotoLibrary
    private let finder: DuplicateFinder
    private let layout = UICollectionViewFlowLayout()
    private let grid: UICollectionView
    private let allButton = BandButton(title: "LÖSCHEN", color: Theme.gone)
    private var source: UICollectionViewDiffableDataSource<Int, Row>!
    private var groups: [String: DuplicateGroup] = [:]
    private var order: [String] = []
    private var isAllShown = false

    init(library: PhotoLibrary, finder: DuplicateFinder) {
        self.library = library
        self.finder = finder
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = Theme.paper
        clipsToBounds = true

        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        grid.backgroundColor = nil
        grid.contentInsetAdjustmentBehavior = .never
        grid.showsVerticalScrollIndicator = false
        grid.alwaysBounceVertical = true
        grid.delegate = self
        grid.register(SummaryCell.self, forCellWithReuseIdentifier: "stand")
        grid.register(GroupCell.self, forCellWithReuseIdentifier: "gruppe")
        addSubview(grid)
        source = UICollectionViewDiffableDataSource(collectionView: grid) { [weak self] grid, path, row in
            self?.cell(for: row, at: path, in: grid) ?? UICollectionViewCell()
        }

        allButton.leading = "Alle Doppelten"
        allButton.accessibilityIdentifier = "alle-doppelten"
        allButton.isHidden = true
        allButton.addAction(UIAction { [weak self] _ in self?.onDeleteAll?() }, for: .touchUpInside)
        addSubview(allButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var barHeight: CGFloat { Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom }

    override func layoutSubviews() {
        super.layoutSubviews()
        allButton.bounds.size = CGSize(width: bounds.width, height: barHeight)
        allButton.center = CGPoint(x: bounds.midX, y: bounds.height - barHeight / 2)
        if grid.frame != bounds {
            grid.frame = bounds
            layout.invalidateLayout()
        }
        let inset = UIEdgeInsets(top: topSpace, left: 0, bottom: isAllShown ? barHeight + 10 : safeAreaInsets.bottom + 10, right: 0)
        if grid.contentInset != inset {
            let isAtTop = grid.contentOffset.y <= -grid.contentInset.top + 1
            grid.contentInset = inset
            if isAtTop { grid.contentOffset.y = -inset.top }
        }
    }

    // MARK: Inhalt

    private func cell(for row: Row, at path: IndexPath, in grid: UICollectionView) -> UICollectionViewCell {
        switch row {
        case .summary:
            let cell = grid.dequeueReusableCell(withReuseIdentifier: "stand", for: path) as! SummaryCell
            cell.show(summary)
            return cell
        case .group(let id):
            let cell = grid.dequeueReusableCell(withReuseIdentifier: "gruppe", for: path) as! GroupCell
            guard let group = groups[id] else { return cell }
            cell.show(group, number: path.item - 1, library: library)
            cell.onOpen = { [weak self] item in self?.onOpen?(id, item) }
            cell.onDelete = { [weak self] in self?.onDelete?(id) }
            cell.onSeparate = { [weak self] in self?.onSeparate?(id) }
            return cell
        }
    }

    private var summary: BandContent {
        let color = Swatch(l: 0.905, c: 0.022, h: 88).uiColor
        switch finder.phase {
        case .idle:
            return BandContent(label: "0 %", leading: "Suche beginnt gleich", color: color)
        case .searching(let done, let total):
            let share = Double(done) / Double(max(1, total))
            return BandContent(label: "\(min(99, Int(share * 100))) %", leading: "\(Format.integer(done)) von \(Format.integer(total)) verglichen",
                               trailing: order.isEmpty ? "" : count(order.count), color: color, progress: min(0.985, share))
        case .finished:
            guard !order.isEmpty else { return BandContent(label: "ALLES EINMALIG", leading: "Keine doppelten Fotos gefunden", color: color) }
            let doomed = finder.doomed
            return BandContent(label: count(order.count).uppercased(), leading: "\(Format.count(doomed.count)) zu viel", trailing: Format.size(doomed.totalBytes), color: color)
        }
    }

    private func count(_ number: Int) -> String { number == 1 ? "1 Gruppe" : "\(Format.integer(number)) Gruppen" }

    /// Übernimmt den Stand der Suche.
    func refresh(animated: Bool) {
        order = finder.groups.map(\.id)
        groups = Dictionary(finder.groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        order = order.filter { groups[$0] != nil }
        var seen = Set<String>()
        order.removeAll { !seen.insert($0).inserted }

        var snapshot = NSDiffableDataSourceSnapshot<Int, Row>()
        snapshot.appendSections([0])
        snapshot.appendItems([.summary] + order.map(Row.group))
        // Sichtbare Zeilen übernehmen Änderungen, ohne ihre Bilder neu zu laden.
        let visible = grid.indexPathsForVisibleItems.compactMap { source.itemIdentifier(for: $0) }.filter { row in
            if case .group(let id) = row { return groups[id] != nil }
            return true
        }
        snapshot.reconfigureItems(visible)
        source.apply(snapshot, animatingDifferences: animated && !Motion.isReduced && window != nil)

        let doomed = finder.doomed
        if !doomed.isEmpty {
            allButton.title = "\(Format.integer(doomed.count)) LÖSCHEN"
            allButton.trailing = Format.size(doomed.totalBytes)
            allButton.accessibilityLabel = "Alle \(Format.count(doomed.count)) löschen, die doppelt sind"
        }
        showAll(!doomed.isEmpty, animated: animated)
    }

    private func showAll(_ isShown: Bool, animated: Bool) {
        guard isShown != isAllShown else { return }
        isAllShown = isShown
        setNeedsLayout()
        layoutIfNeeded()
        let hidden = CGAffineTransform(translationX: 0, y: barHeight)
        if allButton.isHidden {
            allButton.isHidden = false
            allButton.transform = hidden
        }
        UIView.animate(springDuration: animated ? 0.55 : 0.01, bounce: isShown ? 0.22 : 0, options: .allowUserInteraction) {
            self.allButton.transform = isShown ? .identity : hidden
        }
    }

    func scrollToTop() { grid.setContentOffset(CGPoint(x: 0, y: -grid.contentInset.top), animated: false) }

    // MARK: Übergänge

    private func cell(of id: String) -> GroupCell? {
        guard let path = source.indexPath(for: .group(id)) else { return nil }
        return grid.cellForItem(at: path) as? GroupCell
    }

    /// Lage und Bild eines Fotos in der Liste, falls es gerade zu sehen ist
    func tile(of item: PhotoItem, in id: String) -> (frame: CGRect, image: UIImage?)? {
        guard let tile = cell(of: id)?.tile(of: item) else { return nil }
        return (tile.convert(tile.bounds, to: self), tile.photo.image)
    }

    /// Alle sichtbaren überflüssigen Fotos, die gleich zerfallen
    func visibleTiles() -> [(item: PhotoItem, frame: CGRect)] {
        grid.visibleCells.compactMap { $0 as? GroupCell }.flatMap { cell in
            cell.doomedTiles.map { (item: $0.item, frame: $0.view.convert($0.view.bounds, to: self)) }
        }
    }

    /// Lässt die überflüssigen Fotos einer Gruppe zerfallen.
    func dissolve(_ id: String) { cell(of: id)?.dissolve() }
}

extension DuplicatesView: UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        CGSize(width: bounds.width, height: path.item == 0 ? 104 : GroupCell.height(for: bounds.width))
    }

    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool { false }
}

/// Stand der Suche als Band in Dehnschrift
private final class SummaryCell: UICollectionViewCell {
    private let band = BandLayer()
    private var content: BandContent?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.addSublayer(band)
        isAccessibilityElement = true
        accessibilityIdentifier = "doppelte-stand"
        accessibilityTraits = .staticText
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ content: BandContent) {
        self.content = content
        accessibilityLabel = [content.label.capitalized, content.leading, content.trailing].filter { !$0.isEmpty }.joined(separator: ", ")
        draw()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        draw()
    }

    private func draw() {
        guard let content, bounds.width > 40 else { return }
        CATransaction.immediately { band.show(content, in: bounds) }
    }
}

/// Eine Gruppe: links groß, was bleibt, daneben, was zu viel ist
final class GroupCell: UICollectionViewCell {
    var onOpen: ((PhotoItem) -> Void)?
    var onDelete: (() -> Void)?
    var onSeparate: (() -> Void)?

    private static let margin: CGFloat = 14, head: CGFloat = 60, foot: CGFloat = 50

    static func height(for width: CGFloat) -> CGFloat { head + mosaicHeight(for: width) + 10 + foot + 16 }
    private static func mosaicHeight(for width: CGFloat) -> CGFloat { min(420, ((width - 2 * margin) * 0.70).rounded()) }

    private final class Slot {
        let view = CrumblePhoto()
        var item: PhotoItem?
        var request: Int32?
    }

    private let titleLabel = UILabel()
    private let dateLabel = UILabel()
    private let keepAllButton = UIButton(type: .system)
    private let mosaic = UIView()
    private let slots = (0..<5).map { _ in Slot() }
    private let moreLabel = UILabel()
    private let deleteButton = UIButton(type: .system)
    private let compareButton = UIButton(type: .system)
    private weak var library: PhotoLibrary?
    private var group: DuplicateGroup?
    private var isDissolving = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.font = Theme.text(18, .bold, max: 22)
        dateLabel.font = Theme.text(13, max: 16)
        dateLabel.alpha = 0.62
        for label in [titleLabel, dateLabel] {
            label.textColor = Theme.ink
            contentView.addSubview(label)
        }
        mosaic.layer.cornerRadius = 20
        mosaic.layer.cornerCurve = .continuous
        mosaic.clipsToBounds = true
        contentView.addSubview(mosaic)
        for (i, slot) in slots.enumerated() {
            slot.view.isFlipped = i % 2 != 0
            slot.view.isAccessibilityElement = true
            slot.view.accessibilityTraits = .button
            mosaic.addSubview(slot.view)
        }
        moreLabel.font = .systemFont(ofSize: 24, weight: .bold)
        moreLabel.textColor = .white
        moreLabel.textAlignment = .center
        moreLabel.backgroundColor = Theme.ink.withAlphaComponent(0.55)
        mosaic.addSubview(moreLabel)
        mosaic.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))

        var plain = UIButton.Configuration.plain()
        plain.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 0)
        plain.baseForegroundColor = Theme.ink.withAlphaComponent(0.7)
        plain.attributedTitle = AttributedString("Alle behalten", attributes: AttributeContainer([.font: Theme.text(14, .semibold, max: 17)]))
        keepAllButton.configuration = plain
        keepAllButton.addAction(UIAction { [weak self] _ in self?.onSeparate?() }, for: .touchUpInside)
        deleteButton.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        compareButton.configuration = Self.style("Vergleichen", color: Theme.ink.withAlphaComponent(0.075))
        compareButton.addAction(UIAction { [weak self] _ in
            guard let self, let group = self.group else { return }
            self.onOpen?(self.slots[0].item ?? group.best)
        }, for: .touchUpInside)
        for button in [keepAllButton, deleteButton, compareButton] { contentView.addSubview(button) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func style(_ title: String, detail: String = "", color: UIColor) -> UIButton.Configuration {
        var style = UIButton.Configuration.filled()
        style.baseBackgroundColor = color
        style.baseForegroundColor = Theme.ink
        style.background.cornerRadius = 16
        style.cornerStyle = .fixed
        style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        var text = AttributedString(title, attributes: AttributeContainer([.font: Theme.text(16, .bold, max: 19)]))
        if !detail.isEmpty { text += AttributedString("  \(detail)", attributes: AttributeContainer([.font: Theme.text(14, .medium, max: 17)])) }
        style.attributedTitle = text
        style.titleLineBreakMode = .byTruncatingTail
        return style
    }

    func show(_ group: DuplicateGroup, number: Int, library: PhotoLibrary) {
        guard !isDissolving || self.group?.id != group.id else { return }
        let isSame = self.group?.id == group.id
        self.library = library
        self.group = group
        titleLabel.text = "\(group.items.count) ähnliche Fotos"
        dateLabel.text = Format.day(group.date)

        // Groß steht, was bleibt.
        let lead = group.items.first { group.kept.contains($0) } ?? group.best
        let shown = [lead] + group.items.filter { $0 !== lead }
        for (i, slot) in slots.enumerated() {
            let item = i < shown.count ? shown[i] : nil
            slot.view.isHidden = item == nil
            let isChanged = slot.item !== item
            if isChanged { load(item, into: slot) }
            guard let item else { continue }
            let isDoomed = !group.kept.contains(item)
            if isChanged || slot.view.isDoomed != isDoomed { slot.view.setDoomed(isDoomed, animated: isSame && !isChanged) }
            slot.view.badge.text = i == 0 && item === group.best && group.kept.count == 1 ? "Bleibt, \(group.reason.text)" : "Bleibt"
            slot.view.setNeedsLayout()
            slot.view.accessibilityIdentifier = "gruppe-\(number)-bild-\(i)"
            slot.view.accessibilityLabel = "Foto vom \(Format.moment(item.date))"
            slot.view.accessibilityValue = isDoomed ? "wird gelöscht" : "bleibt"
        }
        let rest = shown.count - slots.count
        moreLabel.isHidden = rest <= 0
        moreLabel.text = "+\(rest)"

        let doomed = group.doomed
        deleteButton.isEnabled = !doomed.isEmpty
        deleteButton.configuration = doomed.isEmpty ? Self.style("Alle bleiben", color: Theme.ink.withAlphaComponent(0.04))
            : Self.style("\(doomed.count) löschen", detail: Format.size(doomed.totalBytes), color: Theme.gone)
        deleteButton.accessibilityIdentifier = "gruppe-\(number)-loeschen"
        compareButton.accessibilityIdentifier = "gruppe-\(number)-vergleichen"
        keepAllButton.accessibilityIdentifier = "gruppe-\(number)-behalten"
        setNeedsLayout()
    }

    private func load(_ item: PhotoItem?, into slot: Slot) {
        library?.cancel(slot.request)
        slot.request = nil
        slot.item = item
        slot.view.reset()
        guard let item, let library else { return }
        let side = max(bounds.width * 0.6, 200) * traitCollection.displayScale * (slot === slots[0] ? 1 : 0.6)
        slot.request = library.image(for: item, pixels: CGSize(width: side, height: side), fill: true) { [weak slot] image, _ in
            if slot?.item === item { slot?.view.photo.image = image }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let margin = Self.margin, width = bounds.width - 2 * margin
        let keep = keepAllButton.sizeThatFits(CGSize(width: width, height: 44))
        keepAllButton.frame = CGRect(x: bounds.width - margin - keep.width, y: 10, width: keep.width, height: 44)
        let title = titleLabel.font.lineHeight, date = dateLabel.font.lineHeight, y = 14 + (38 - title - date) / 2
        titleLabel.frame = CGRect(x: margin + 2, y: y, width: keepAllButton.frame.minX - margin - 8, height: title)
        dateLabel.frame = CGRect(x: margin + 2, y: y + title, width: titleLabel.frame.width, height: date)

        mosaic.frame = CGRect(x: margin, y: Self.head, width: width, height: Self.mosaicHeight(for: bounds.width))
        let count = min(slots.count, group?.items.count ?? 0), gap: CGFloat = 3, full = mosaic.bounds
        let big = CGRect(x: 0, y: 0, width: (full.width * (count == 2 ? 0.58 : 0.60)).rounded(), height: full.height)
        let side = CGRect(x: big.maxX + gap, y: 0, width: full.width - big.maxX - gap, height: full.height)
        let w = (side.width - gap) / 2, h = (side.height - gap) / 2
        func quarter(_ x: CGFloat, _ y: CGFloat) -> CGRect { CGRect(x: side.minX + x * (w + gap), y: y * (h + gap), width: w, height: h) }
        let top = CGRect(x: side.minX, y: 0, width: side.width, height: h), bottom = top.offsetBy(dx: 0, dy: h + gap)
        let places: [CGRect]
        switch count {
        case ..<3: places = [big, side]
        case 3: places = [big, top, bottom]
        case 4: places = [big, quarter(0, 0), quarter(1, 0), bottom]
        default: places = [big, quarter(0, 0), quarter(1, 0), quarter(0, 1), quarter(1, 1)]
        }
        for (slot, place) in zip(slots, places) { slot.view.frame = place }
        moreLabel.frame = places[places.count - 1]

        let foot = CGRect(x: margin, y: mosaic.frame.maxY + 10, width: width, height: Self.foot), part = (width * 0.58).rounded()
        deleteButton.frame = CGRect(x: foot.minX, y: foot.minY, width: part, height: foot.height)
        compareButton.frame = CGRect(x: foot.minX + part + 8, y: foot.minY, width: width - part - 8, height: foot.height)
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: mosaic)
        guard !isDissolving, let slot = slots.first(where: { !$0.view.isHidden && $0.view.frame.contains(point) }), let item = slot.item else { return }
        onOpen?(item)
    }

    func tile(of item: PhotoItem) -> CrumblePhoto? { slots.first { $0.item === item && !$0.view.isHidden }?.view }

    var doomedTiles: [(item: PhotoItem, view: UIView)] {
        slots.compactMap { slot in
            guard let item = slot.item, slot.view.isDoomed, !slot.view.isHidden else { return nil }
            return (item: item, view: slot.view)
        }
    }

    func dissolve() {
        isDissolving = true
        for slot in slots where slot.view.isDoomed { slot.view.dissolve() }
        UIView.animate(withDuration: 0.3) {
            self.moreLabel.alpha = 0
            self.deleteButton.alpha = 0
            self.compareButton.alpha = 0
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        for slot in slots { load(nil, into: slot) }
        group = nil
        isDissolving = false
        for view in [moreLabel, deleteButton, compareButton] as [UIView] { view.alpha = 1 }
        onOpen = nil
        onDelete = nil
        onSeparate = nil
    }
}
