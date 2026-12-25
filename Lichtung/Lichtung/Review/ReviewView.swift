import UIKit

/// Letzter Blick auf alles, was weg soll. Antippen rettet ein Foto.
final class ReviewView: UIView {
    var onBack: (() -> Void)?
    var onDelete: (() -> Void)?
    var onChange: ((PhotoItem, Verdict) -> Void)?

    private let library: PhotoLibrary
    private let haptics: Haptics
    private let grid: UICollectionView
    private let layout = UICollectionViewFlowLayout()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let backButton = UIButton(type: .system)
    private let shade = CAGradientLayer()
    private let deleteButton = BandButton(title: "LÖSCHEN", color: Theme.gone)
    private var items: [PhotoItem] = []

    init(library: PhotoLibrary, haptics: Haptics) {
        self.library = library
        self.haptics = haptics
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        backgroundColor = Theme.ink
        clipsToBounds = true

        layout.minimumInteritemSpacing = 3
        layout.minimumLineSpacing = 3
        grid.backgroundColor = nil
        grid.contentInsetAdjustmentBehavior = .never
        grid.showsVerticalScrollIndicator = false
        grid.showsHorizontalScrollIndicator = false
        grid.alwaysBounceVertical = true
        grid.register(CrumbleCell.self, forCellWithReuseIdentifier: "foto")
        grid.dataSource = self
        grid.delegate = self
        addSubview(grid)

        shade.colors = [Theme.ink.cgColor, Theme.ink.withAlphaComponent(0.92).cgColor, Theme.ink.withAlphaComponent(0).cgColor]
        shade.locations = [0, 0.62, 1]
        layer.addSublayer(shade)

        titleLabel.font = Theme.text(16, .semibold)
        subtitleLabel.font = Theme.text(13)
        subtitleLabel.alpha = 0.74
        subtitleLabel.text = "Tippe auf ein Foto, um es zu retten"
        for label in [titleLabel, subtitleLabel] {
            label.textColor = .white
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            addSubview(label)
        }
        RoundButton.style(backButton, symbol: "chevron.left", label: "Zurück", identifier: "pruefen-zurueck")
        backButton.addAction(UIAction { [weak self] _ in self?.onBack?() }, for: .touchUpInside)
        addSubview(backButton)

        deleteButton.leading = "Endgültig entscheiden"
        deleteButton.accessibilityIdentifier = "loeschen"
        deleteButton.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)
        addSubview(deleteButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = safeAreaInsets.top + 6
        let bar = Theme.bandHeight(in: bounds.height) + safeAreaInsets.bottom
        backButton.frame = CGRect(x: 10, y: top, width: 46, height: 46)
        let title = titleLabel.font.lineHeight, subtitle = subtitleLabel.font.lineHeight
        let y = top + (46 - title - subtitle - 1) / 2
        titleLabel.frame = CGRect(x: 64, y: y, width: bounds.width - 128, height: title)
        subtitleLabel.frame = CGRect(x: 64, y: y + title + 1, width: bounds.width - 128, height: subtitle)
        CATransaction.immediately { shade.frame = CGRect(x: 0, y: 0, width: bounds.width, height: top + 74) }
        deleteButton.bounds.size = CGSize(width: bounds.width, height: bar)
        deleteButton.center = CGPoint(x: bounds.midX, y: bounds.height - bar / 2)
        if grid.frame != bounds {
            grid.frame = bounds
            let side = ((bounds.width - 6) / 3).rounded(.down)
            layout.itemSize = CGSize(width: side, height: side)
            layout.invalidateLayout()
        }
        grid.contentInset = UIEdgeInsets(top: top + 56, left: 0, bottom: bar + 12, right: 0)
    }

    func show(_ items: [PhotoItem]) {
        self.items = items
        setNeedsLayout()
        layoutIfNeeded()
        grid.reloadData()
        grid.setContentOffset(CGPoint(x: 0, y: -grid.contentInset.top), animated: false)
        updateTitle()
        deleteButton.transform = CGAffineTransform(translationX: 0, y: deleteButton.bounds.height)
        UIView.animate(springDuration: 0.55, bounce: 0.22, delay: 0.1) { self.deleteButton.transform = .identity }
        // Die Kacheln treten nacheinander auf.
        grid.layoutIfNeeded()
        guard !Motion.isReduced else { return }
        for cell in grid.visibleCells {
            guard let index = grid.indexPath(for: cell)?.item else { continue }
            cell.alpha = 0
            cell.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
            UIView.animate(springDuration: 0.5, bounce: 0.25, delay: Double(min(index, 24)) * 0.026, options: .allowUserInteraction) {
                cell.alpha = 1
                cell.transform = .identity
            }
        }
    }

    private var doomed: [PhotoItem] { items.filter { $0.verdict == .drop } }

    private func updateTitle() {
        let marked = doomed
        titleLabel.text = marked.isEmpty ? "Nichts markiert" : "\(Format.count(marked)), \(Format.size(marked.totalBytes))"
        deleteButton.trailing = marked.isEmpty ? "" : Format.size(marked.totalBytes)
        deleteButton.accessibilityLabel = "\(Format.count(marked)) löschen"
        if !marked.isEmpty { deleteButton.title = "\(Format.integer(marked.count)) LÖSCHEN" }
        let isHidden = marked.isEmpty
        UIView.animate(springDuration: 0.5, bounce: 0.18) {
            self.deleteButton.transform = isHidden ? CGAffineTransform(translationX: 0, y: self.deleteButton.bounds.height) : .identity
        }
    }

    /// Sichtbare Kacheln, die gleich zerfallen
    func visibleTiles() -> [(item: PhotoItem, frame: CGRect)] {
        let tiles = grid.indexPathsForVisibleItems.sorted().compactMap { path -> (PhotoItem, CGRect)? in
            guard items[path.item].verdict == .drop, let cell = grid.cellForItem(at: path) else { return nil }
            return (items[path.item], cell.convert(cell.bounds, to: self))
        }
        return tiles
    }
}

extension ReviewView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "foto", for: indexPath) as! CrumbleCell
        let item = items[indexPath.item]
        cell.show(item, seed: indexPath.item)
        let side = layout.itemSize.width * traitCollection.displayScale
        cell.request = library.image(for: item, pixels: CGSize(width: side, height: side), fill: true) { [weak cell] image, _ in
            if cell?.item === item { cell?.photo.image = image }
        }
        cell.onReuse = { [weak library] request in library?.cancel(request) }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        let item = items[indexPath.item]
        let verdict: Verdict = item.verdict == .drop ? .keep : .drop
        onChange?(item, verdict)
        if verdict == .keep { haptics.stay() } else { haptics.crumble() }
        (collectionView.cellForItem(at: indexPath) as? CrumbleCell)?.setDoomed(verdict == .drop, animated: true)
        updateTitle()
    }
}

/// Kachel, deren Rand schon bröckelt. Wird das Foto gerettet, wächst der Rand wieder zu.
private final class CrumbleCell: UICollectionViewCell {
    let photo = UIImageView()
    private let crumble = CALayer()
    private let badge = UILabel()
    private(set) var item: PhotoItem?
    var request: Int32?
    var onReuse: ((Int32) -> Void)?

    /// Masken vom heilen Foto (0) bis zum bröckelnden Rand (letzte)
    private static let masks: [CGImage] = {
        let cells = 26, steps = 11
        var order: [Double] = []
        for y in 0..<cells {
            for x in 0..<cells {
                let u = (Double(x) + 0.5) / Double(cells), v = (Double(y) + 0.5) / Double(cells)
                let edge = min(1 - u, (1 - v) * 1.3)
                order.append(edge * 1.15 + 0.08 * sin(Double(x) * 0.9 + Double(y) * 0.5) + Double.random(in: 0...0.34))
            }
        }
        return (0..<steps).compactMap { step in
            let threshold = 0.30 * Double(step) / Double(steps - 1)
            var bytes = [UInt8](repeating: 0, count: cells * cells * 4)
            for i in 0..<cells * cells {
                let isSolid = step == 0 || order[i] >= threshold
                bytes[i * 4 + 3] = isSolid ? 255 : 0
            }
            guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(width: cells, height: cells, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cells * 4,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.clipsToBounds = true
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.backgroundColor = UIColor(white: 0.18, alpha: 1)
        contentView.addSubview(photo)
        crumble.magnificationFilter = .nearest
        crumble.contentsGravity = .resize
        photo.layer.mask = crumble

        badge.text = "Bleibt"
        badge.font = Theme.text(13, .semibold)
        badge.textColor = Theme.ink
        badge.backgroundColor = Theme.light
        badge.textAlignment = .center
        badge.clipsToBounds = true
        contentView.addSubview(badge)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        photo.frame = contentView.bounds
        CATransaction.immediately { crumble.frame = photo.bounds }
        let size = badge.sizeThatFits(bounds.size)
        badge.bounds.size = CGSize(width: size.width + 18, height: size.height + 6)
        badge.layer.cornerRadius = badge.bounds.height / 2
        badge.center = CGPoint(x: 8 + badge.bounds.width / 2, y: bounds.height - 7 - badge.bounds.height / 2)
    }

    func show(_ item: PhotoItem, seed: Int) {
        self.item = item
        // Gespiegelte Masken, damit nicht jede Kachel gleich bröckelt
        crumble.transform = CATransform3DMakeScale(1, seed % 2 == 0 ? 1 : -1, 1)
        accessibilityIdentifier = "kachel-\(seed)"
        setDoomed(item.verdict == .drop, animated: false)
    }

    func setDoomed(_ isDoomed: Bool, animated: Bool) {
        accessibilityLabel = item.map { "\($0.isVideo ? "Video" : "Foto") vom \(Format.day($0.date))" }
        accessibilityValue = isDoomed ? "wird gelöscht" : "bleibt"
        let goal = isDoomed ? Self.masks.last : Self.masks.first
        if animated, !Motion.isReduced {
            let steps = CAKeyframeAnimation(keyPath: "contents")
            steps.values = isDoomed ? Self.masks : Self.masks.reversed()
            steps.calculationMode = .discrete
            steps.duration = 0.38
            crumble.add(steps, forKey: "crumble")
        }
        CATransaction.immediately { crumble.contents = goal }
        let changes = {
            self.photo.alpha = isDoomed ? 0.62 : 1
            self.badge.transform = isDoomed ? CGAffineTransform(translationX: 0, y: 44) : .identity
        }
        if animated {
            photo.transform = CGAffineTransform(scaleX: 0.93, y: 0.93)
            UIView.animate(springDuration: 0.45, bounce: 0.35) {
                changes()
                self.photo.transform = .identity
            }
        } else {
            changes()
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let request { onReuse?(request) }
        request = nil
        item = nil
        photo.image = nil
        crumble.removeAllAnimations()
        alpha = 1
        transform = .identity
    }
}
