import UIKit

/// Startseite: Die Mediathek als randlose Farbschichten. Jede Schicht ist ein Jahr, ihre Höhe zeigt den Speicherplatz.
/// Ein Tipp klappt die Monate darunter auf.
///
/// Eine durchsichtige `UIScrollView` liefert nur die Scrollphysik. Gezeichnet wird darunter, damit sich Höhe,
/// Schrift und Krümmung jeder Schicht in jedem Bild neu berechnen lassen.
final class StrataView: UIView {
    /// Eine Zeile mit einem oder mehreren Bändern
    struct RowModel {
        var key: String
        var height: Double
        var cells: [CellModel]
    }

    struct CellModel {
        var key: String
        var content: BandContent
        var accessibilityLabel: String
        var isSelectable = true
    }

    var onSelect: ((_ key: String) -> Void)?
    /// Die Schicht füllt den Bildschirm und ist schwarz geworden.
    var onOpened: (() -> Void)?
    var onClosed: (() -> Void)?

    private final class Cell {
        var model: CellModel
        var layer: BandLayer?
        init(_ model: CellModel) { self.model = model }
    }

    private final class Row {
        let key: String
        var cells: [Cell]
        var height: Spring
        var goal: Double
        var press = Spring(0, stiffness: 320, damping: 20)
        var startsAt: Double?
        /// Klappt gerade zu und verschwindet danach
        var isLeaving = false
        /// Liegt beim Auftritt weit unterhalb des Bildschirms und springt gleich auf ihre Höhe
        var isFar = false
        init(_ model: RowModel) {
            key = model.key
            cells = model.cells.map(Cell.init)
            goal = model.height
            height = Spring(model.height, stiffness: 150, damping: 17)
        }
    }

    private struct Transition {
        var row: Row
        var cell: Int
        var growth = Spring(0, stiffness: 150, damping: 21)
        var flood = 0.0
        var start: Double
        var isOpening: Bool
        var hasReported = false
    }

    private let canvas = UIView()
    private let scroll = PressScrollView()
    private let proxies = UIView()
    private var rows: [Row] = []
    private var pool: [BandLayer] = []
    private var transition: Transition?
    private var wobble = Spring(0, stiffness: 120, damping: 11)
    private var lastOffset = 0.0
    private var needsLayer = true { didSet { if needsLayer { wake?() } } }
    /// Weckt den Takt der App, sobald es wieder etwas zu zeichnen gibt.
    var wake: (() -> Void)?
    /// Platz für die Knöpfe am oberen Rand
    var topSpace: Double = 0 { didSet { if topSpace != oldValue { updateContentSize(); needsLayer = true } } }
    /// Platz für den roten Knopf am unteren Rand
    var bottomSpace: Double = 0 { didSet { if bottomSpace != oldValue { updateContentSize() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.paper
        clipsToBounds = true
        canvas.isUserInteractionEnabled = false
        scroll.backgroundColor = nil
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        scroll.onPress = { [weak self] point in self?.press(at: point) }
        scroll.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        proxies.isUserInteractionEnabled = false
        scroll.addSubview(proxies)
        addSubview(canvas)
        addSubview(scroll)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard scroll.frame != bounds else { return }
        canvas.frame = bounds
        scroll.frame = bounds
        updateContentSize()
        needsLayer = true
    }

    // MARK: Inhalt

    /// `delay` lässt die Zeilen nacheinander aufgehen.
    func show(_ models: [RowModel], animated: Bool, delay: Double? = nil, now: Double = CACurrentMediaTime()) {
        let old = Dictionary(rows.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        let known = Set(models.map(\.key))
        // Nur was gerade zu sehen ist, geht nacheinander auf. Alles andere steht sofort an seinem Platz.
        var above = 0.0
        let first = models.firstIndex { model in
            above += model.height
            return above > Double(scroll.contentOffset.y)
        } ?? 0
        let previous = rows
        rows = models.enumerated().map { index, model in
            let row: Row
            if let existing = old[model.key] {
                row = existing
                row.isLeaving = false
                row.goal = model.height
                if existing.cells.map(\.model.key) == model.cells.map(\.key) {
                    for (cell, new) in zip(existing.cells, model.cells) { cell.model = new }
                } else {
                    existing.cells.forEach(recycle)
                    existing.cells = model.cells.map(Cell.init)
                }
            } else {
                row = Row(model)
                if animated { row.height.snap(to: 0) }
            }
            if let delay, animated, !Motion.isReduced, index >= first {
                row.height.snap(to: 0)
                row.startsAt = now + 0.08 + Double(min(index - first, 14)) * delay
                row.isFar = index - first > 16
            } else if animated, !Motion.isReduced, delay == nil {
                // Wartet die Zeile noch auf ihren Auftritt, bleibt es bei der Reihenfolge.
                if row.startsAt == nil { row.height.target = model.height }
            } else {
                row.startsAt = nil
                row.height.snap(to: model.height)
            }
            return row
        }
        // Was wegfällt, klappt an seiner Stelle zu.
        var anchor: Row?
        for row in previous {
            if known.contains(row.key) {
                anchor = row
            } else if animated, delay == nil, !Motion.isReduced, row.height.value > 1, transition?.row !== row {
                row.isLeaving = true
                row.goal = 0
                row.height.target = 0
                row.startsAt = nil
                rows.insert(row, at: anchor.flatMap { a in rows.firstIndex { $0 === a } }.map { $0 + 1 } ?? 0)
                anchor = row
            } else {
                row.cells.forEach(recycle)
            }
        }
        updateContentSize()
        rebuildProxies()
        needsLayer = true
    }

    private var contentHeight: Double { rows.reduce(0) { $0 + $1.goal } + topSpace + bottomSpace }

    private func updateContentSize() {
        let size = CGSize(width: bounds.width, height: contentHeight)
        if scroll.contentSize != size { scroll.contentSize = size }
        layoutProxies()
    }

    func scrollToTop() { scroll.setContentOffset(.zero, animated: false) }

    /// Rollt so, dass die Zeile `key` samt den `count` folgenden möglichst ganz zu sehen ist.
    func reveal(_ key: String, andNext count: Int) {
        let standing = rows.filter { !$0.isLeaving }
        guard let index = standing.firstIndex(where: { $0.key == key }) else { return }
        let top = standing[..<index].reduce(0) { $0 + $1.goal }, height = standing[index...].prefix(count + 1).reduce(0) { $0 + $1.goal }
        let visible = Double(bounds.height) - topSpace - bottomSpace, offset = Double(scroll.contentOffset.y)
        var goal = offset
        if top + height > goal + visible { goal = top + height - visible }
        if top < goal { goal = top }
        goal = clamp(goal, 0, max(0, contentHeight - Double(bounds.height)))
        if abs(goal - offset) > 1 { scroll.setContentOffset(CGPoint(x: 0, y: goal), animated: !Motion.isReduced) }
    }

    // MARK: Takt

    /// Gibt zurück, ob sich noch etwas bewegt.
    func tick(_ beat: Beat) -> Bool {
        var isActive = needsLayer || scroll.isDragging || scroll.isDecelerating || transition != nil
        let offset = Double(scroll.contentOffset.y)
        let speed = (offset - lastOffset) / max(beat.dt, 0.004)
        lastOffset = offset
        wobble.target = Motion.isReduced || transition != nil ? 0 : clamp(-speed * 0.020, -44, 44)
        if abs(wobble.target) < 0.5 { wobble.target = 0 }
        wobble.step(beat.dt)
        isActive = isActive || !wobble.isAtRest

        for row in rows {
            if let start = row.startsAt {
                isActive = true
                if beat.now >= start {
                    row.startsAt = nil
                    if row.isFar { row.height.snap(to: row.goal) } else { row.height.target = row.goal }
                }
            }
            if !row.height.isAtRest || !row.press.isAtRest { isActive = true }
            row.height.step(beat.dt)
            row.press.step(beat.dt)
        }
        for row in rows where row.isLeaving && row.height.value < 1 { row.cells.forEach(recycle) }
        rows.removeAll { $0.isLeaving && $0.height.value < 1 }
        advanceTransition(beat)
        guard isActive else { return false }
        needsLayer = false
        draw()
        return true
    }

    func redraw() { needsLayer = true }

    // MARK: Zeichnen

    private func frames() -> [(top: Double, bottom: Double)] {
        let height = Double(bounds.height), offset = Double(scroll.contentOffset.y)
        let lens = Lens(height: height - topSpace, offset: offset, contentHeight: contentHeight - topSpace, wobble: wobble.value, isFlat: Motion.isReduced)
        let pull = max(0, -offset), start = max(0, offset)
        var y = 0.0
        return rows.enumerated().map { index, row in
            var h = max(0, row.height.value) + row.press.value * 16
            if index == 0 { h += pull }   // Ziehen am Anfang dehnt die erste Schicht
            let top = lens.map(y - start)
            y += h
            return (topSpace + top, topSpace + lens.map(y - start))
        }
    }

    private func draw() {
        guard bounds.width > 0 else { return }
        let width = Double(bounds.width), height = Double(bounds.height), frames = frames()

        // Beim Öffnen weichen die anderen Schichten nach oben und unten aus.
        var above = 0.0, below = 0.0, openTop = 0.0, openBottom = height
        let openIndex = transition.flatMap { t in rows.firstIndex { $0 === t.row } }
        if let transition, let openIndex {
            let k = transition.growth.value
            openTop = mix(frames[openIndex].top, 0, k)
            openBottom = mix(frames[openIndex].bottom, height, k)
            above = openTop - frames[openIndex].top
            below = openBottom - frames[openIndex].bottom
        }

        CATransaction.immediately {
            for (index, row) in rows.enumerated() {
                let count = Double(row.cells.count)
                if let transition, index == openIndex {
                    let k = transition.growth.value, chosen = Double(transition.cell)
                    let left = mix(width * chosen / count, 0, k), right = mix(width * (chosen + 1) / count, width, k)
                    for (i, cell) in row.cells.enumerated() {
                        let x = width * Double(i) / count, w = width / count
                        if i == transition.cell {
                            let rect = CGRect(x: left, y: openTop, width: right - left, height: openBottom - openTop)
                            show(cell, in: rect, pose: .init(openness: k, flood: transition.flood), front: true)
                        } else {
                            let shift = i < transition.cell ? left - width * chosen / count : right - width * (chosen + 1) / count
                            show(cell, in: CGRect(x: x + shift, y: openTop, width: w, height: openBottom - openTop), pose: .init(openness: k))
                        }
                    }
                    continue
                }
                let shift = openIndex.map { index < $0 ? above : below } ?? 0
                let top = frames[index].top + shift, bottom = frames[index].bottom + shift
                let isVisible = bottom > (openIndex == nil ? topSpace : 0) - 2 && top < height + 2 && bottom - top > 0.3
                for (i, cell) in row.cells.enumerated() {
                    guard isVisible else {
                        recycle(cell)
                        continue
                    }
                    // Schwarze Bänder und Monate trennt eine feine helle Linie.
                    let gap = cell.model.content.isInverse || cell.model.content.spine != nil ? 0.75 : 0
                    let x = width * Double(i) / count
                    let rect = CGRect(x: x + (i > 0 ? gap : 0), y: top + gap, width: width / count - (i > 0 ? gap : 0) - (i < row.cells.count - 1 ? gap + 0.6 : 0),
                                      height: bottom - top - gap - (gap > 0 ? 0.6 : 0))
                    show(cell, in: rect, pose: .init())
                }
            }
        }
    }

    private func show(_ cell: Cell, in rect: CGRect, pose: BandLayer.Pose, front: Bool = false) {
        guard rect.width > 0.4, rect.height > 0.4 else { return recycle(cell) }
        let band: BandLayer
        if let existing = cell.layer {
            band = existing
        } else {
            band = pool.popLast() ?? BandLayer()
            band.reuse()
            canvas.layer.addSublayer(band)
            cell.layer = band
        }
        band.zPosition = front ? 10 : 0
        band.show(cell.model.content, in: rect, pose: pose)
    }

    private func recycle(_ cell: Cell) {
        guard let band = cell.layer else { return }
        cell.layer = nil
        band.removeFromSuperlayer()
        pool.append(band)
    }

    // MARK: Öffnen und Schließen

    var isInTransition: Bool { transition != nil }
    var isEmpty: Bool { rows.isEmpty }

    func open(_ key: String, now: Double) {
        guard transition == nil, let row = rows.first(where: { $0.cells.contains { $0.model.key == key } }),
              let index = row.cells.firstIndex(where: { $0.model.key == key }) else { return }
        scroll.setContentOffset(scroll.contentOffset, animated: false)
        scroll.isUserInteractionEnabled = false
        row.press.target = 0
        var next = Transition(row: row, cell: index, start: now, isOpening: true)
        next.growth.target = 1
        transition = next
        needsLayer = true
    }

    /// Läuft rückwärts: Die Schwärze zieht sich in die Buchstaben zurück, dann schrumpft die Schicht an ihren Platz.
    func close(_ key: String?, now: Double) {
        guard let key, let row = rows.first(where: { $0.cells.contains { $0.model.key == key } }),
              let index = row.cells.firstIndex(where: { $0.model.key == key }) else {
            transition = nil
            scroll.isUserInteractionEnabled = true
            needsLayer = true
            onClosed?()
            return
        }
        reveal(row)
        row.height.snap(to: row.goal)
        var next = Transition(row: row, cell: index, start: now, isOpening: false)
        next.growth.snap(to: 1)
        next.growth.tune(stiffness: 130, damping: 19)
        next.flood = 1
        transition = next
        needsLayer = true
    }

    /// Hebt den Übergang ohne Animation auf.
    func resetTransition() {
        transition = nil
        scroll.isUserInteractionEnabled = true
        needsLayer = true
    }

    private func reveal(_ row: Row) {
        var top = 0.0
        for other in rows {
            if other === row { break }
            top += other.goal
        }
        let visible = Double(bounds.height) - topSpace, offset = Double(scroll.contentOffset.y)
        guard top < offset || top + row.goal > offset + visible - bottomSpace else { return }
        scroll.contentOffset.y = clamp(top + row.goal / 2 - visible / 2, 0, max(0, contentHeight - Double(bounds.height)))
        lastOffset = Double(scroll.contentOffset.y)
    }

    private func advanceTransition(_ beat: Beat) {
        guard var current = transition else { return }
        let elapsed = beat.now - current.start
        if current.isOpening {
            current.growth.step(beat.dt)
            current.flood = clamp((elapsed - 0.24) / 0.36)
            transition = current
            if current.flood >= 1, !current.hasReported {
                transition?.hasReported = true
                onOpened?()
            }
        } else {
            current.flood = 1 - clamp(elapsed / 0.30)
            if elapsed > 0.12 {
                current.growth.target = 0
                current.growth.step(beat.dt)
            }
            transition = current
            if (current.growth.isAtRest && current.flood <= 0) || elapsed > 1.6 {
                transition = nil
                scroll.isUserInteractionEnabled = true
                needsLayer = true
                onClosed?()
            }
        }
    }

    // MARK: Berührung

    private func hit(_ point: CGPoint) -> (row: Row, cell: Cell)? {
        guard let index = frames().firstIndex(where: { Double(point.y) >= $0.top && Double(point.y) < $0.bottom }) else { return nil }
        let row = rows[index], count = row.cells.count
        guard !row.isLeaving else { return nil }
        let column = min(count - 1, max(0, Int(point.x / bounds.width * CGFloat(count))))
        return (row, row.cells[column])
    }

    private func press(at point: CGPoint?) {
        for row in rows where row.press.target != 0 { row.press.target = 0 }
        if let point, let (row, cell) = hit(point), cell.model.isSelectable { row.press.target = 1 }
        needsLayer = true
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        // Ein Tipp, der nur das Ausrollen anhält, soll nichts öffnen.
        guard transition == nil, !scroll.wasMoving, let (_, cell) = hit(gesture.location(in: self)), cell.model.isSelectable else { return }
        onSelect?(cell.model.key)
    }

    // MARK: Bedienungshilfen

    /// Unsichtbare Stellvertreter an den flachen Positionen, damit VoiceOver jede Schicht kennt und dorthin scrollen kann
    private final class Proxy: UIView {
        var key = ""
        var action: ((String) -> Void)?
        override func accessibilityActivate() -> Bool {
            action?(key)
            return true
        }
    }

    private func rebuildProxies() {
        let models = rows.filter { !$0.isLeaving }.flatMap { $0.cells.map(\.model) }
        // Bestehende Stellvertreter bleiben, damit VoiceOver beim Aktualisieren nicht die Stelle verliert.
        if proxies.subviews.map({ ($0 as? Proxy)?.key }) != models.map(\.key) {
            proxies.subviews.forEach { $0.removeFromSuperview() }
            for model in models {
                let proxy = Proxy()
                proxy.key = model.key
                proxy.isAccessibilityElement = true
                proxy.accessibilityIdentifier = model.key
                proxies.addSubview(proxy)
            }
        }
        for (view, model) in zip(proxies.subviews, models) {
            view.accessibilityLabel = model.accessibilityLabel
            view.accessibilityTraits = model.isSelectable ? .button : .header
            (view as? Proxy)?.action = { [weak self] key in if self?.transition == nil, model.isSelectable { self?.onSelect?(key) } }
        }
        layoutProxies()
    }

    private func layoutProxies() {
        proxies.frame = CGRect(x: 0, y: 0, width: bounds.width, height: contentHeight)
        var y = topSpace, index = 0
        for row in rows where !row.isLeaving {
            for (i, _) in row.cells.enumerated() where index < proxies.subviews.count {
                let w = Double(bounds.width) / Double(row.cells.count)
                proxies.subviews[index].frame = CGRect(x: w * Double(i), y: y, width: w, height: row.goal)
                index += 1
            }
            y += row.goal
        }
    }
}

extension StrataView: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        needsLayer = true
    }
}

/// Meldet den aufgesetzten Finger sofort, auch wenn daraus ein Scrollen werden kann.
private final class PressScrollView: UIScrollView {
    var onPress: ((CGPoint?) -> Void)?
    /// Ob die Liste noch ausrollte, als der Finger aufsetzte
    private(set) var wasMoving = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if event?.type == .touches { wasMoving = isDecelerating }
        return super.hitTest(point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if let superview, !wasMoving { onPress?(touches.first?.location(in: superview)) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        onPress?(nil)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        onPress?(nil)
    }
}
