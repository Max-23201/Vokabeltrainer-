import Photos
import UIKit

/// Zugang zur Mediathek des iPhones: laden, Größen lesen, Farben bestimmen, löschen.
@MainActor
final class PhotoLibrary {
    enum Access { case undecided, denied, limited, full }

    /// alle Aufnahmen, neueste zuerst
    private(set) var items: [PhotoItem] = []
    private(set) var months: [Stack] = []
    private(set) var specials: [Stack] = []
    let ledger = Ledger(url: Ledger.defaultURL)

    /// Stapel, Größen oder Farben haben sich geändert
    var onUpdate: (() -> Void)?
    /// Außerhalb der App wurde etwas an der Mediathek geändert.
    var onExternalChange: (() -> Void)?

    private var index = AssetIndex()
    private let manager = PHCachingImageManager()
    private let facts = PhotoFacts()
    private let crashGuard = CrashGuard()
    private var watcher: LibraryWatcher?
    private var loading: Task<Void, Never>?
    private var analysis: Task<Void, Never>?
    /// Monate, von denen sich in dieser Sitzung keine Farbe lesen ließ
    private var colorless = Set<Int>()
    private var lastLoad = 0.0
    /// Mindestabstand zwischen zwei Ladevorgängen, die von außen angestoßen werden. Wächst mit der Größe der Mediathek.
    private var loadPause = 10.0
    private var lastUpdate = 0.0
    private var isUpdateScheduled = false
    private var isReloadScheduled = false

    // MARK: Zugriff

    var access: Access {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: return .full
        case .limited: return .limited
        case .notDetermined: return .undecided
        default: return .denied
        }
    }

    func requestAccess() async -> Access {
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return access
    }

    // MARK: Laden

    private struct Snapshot: @unchecked Sendable {
        var index: AssetIndex
        var items: [PhotoItem]
    }

    /// Lädt die Mediathek neu. Mehrere Anfragen laufen nacheinander, nie gleichzeitig.
    func reload() async {
        let previous = loading
        let task = Task { [weak self] in
            await previous?.value
            await self?.load()
        }
        loading = task
        await task.value
    }

    private func load() async {
        let sizes = facts.sizes, start = CACurrentMediaTime()
        let snapshot = await Task.detached(priority: .userInitiated) { Self.load(sizes: sizes) }.value
        index = snapshot.index
        items = snapshot.items
        lastLoad = CACurrentMediaTime()
        loadPause = max(10, (lastLoad - start) * 12)
        ledger.apply(to: items, prune: access == .full)
        regroup()
        if watcher == nil {
            let watcher = LibraryWatcher { [weak self] removed, hasNew in
                MainActor.assumeIsolated { self?.libraryChanged(removed: removed, hasNew: hasNew) }
            }
            PHPhotoLibrary.shared().register(watcher)
            self.watcher = watcher
        }
        if let fetch = index.fetch { watcher?.watch(fetch) }
        let previous = analysis
        previous?.cancel()
        analysis = Task { [weak self] in
            await previous?.value
            await self?.analyse()
        }
    }

    nonisolated private static func fetchAll() -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = [.typeUserLibrary]
        return PHAsset.fetchAssets(with: options)
    }

    /// Geht alle Aufnahmen in kleinen Portionen durch, damit der Speicher auch bei Zehntausenden Fotos klein bleibt.
    nonisolated private static func forEach(in fetch: PHFetchResult<PHAsset>, _ body: @escaping (PHAsset, Int) -> Void) {
        let count = fetch.count
        for start in stride(from: 0, to: count, by: 500) {
            autoreleasepool {
                fetch.enumerateObjects(at: IndexSet(integersIn: start..<min(start + 500, count)), options: []) { asset, position, _ in body(asset, position) }
            }
        }
    }

    nonisolated private static func load(sizes: [String: Int64]) -> Snapshot {
        let fetch = fetchAll()
        var items: [PhotoItem] = []
        var positions: [String: Int] = [:]
        items.reserveCapacity(fetch.count)
        positions.reserveCapacity(fetch.count)
        forEach(in: fetch) { asset, position in
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            let item = PhotoItem(
                id: asset.localIdentifier,
                date: asset.creationDate ?? asset.modificationDate ?? .distantPast,
                width: asset.pixelWidth,
                height: asset.pixelHeight,
                duration: asset.duration,
                isVideo: asset.mediaType == .video,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isFavorite: asset.isFavorite,
                bytes: sizes[String(asset.localIdentifier.prefix(36))]
            )
            items.append(item)
            positions[item.id] = position
        }
        // Aufnahmen ohne Aufnahmedatum können aus der Reihe fallen.
        items.sort { $0.date > $1.date }
        return Snapshot(index: AssetIndex(fetch: fetch, positions: positions), items: items)
    }

    nonisolated private static func freshIndex() -> AssetIndex {
        let fetch = fetchAll()
        var positions: [String: Int] = [:]
        positions.reserveCapacity(fetch.count)
        forEach(in: fetch) { asset, position in positions[asset.localIdentifier] = position }
        return AssetIndex(fetch: fetch, positions: positions)
    }

    /// Bildet die Stapel neu. Bereits gewählte Farben bleiben.
    func regroup() {
        months = Stacks.months(items)
        for stack in months { if case .month(let key) = stack.kind, let known = facts.colors[key] { stack.color = known } }
        specials = Stacks.special(items, now: Date())
        lastUpdate = CACurrentMediaTime()
        onUpdate?()
    }

    /// Meldet Fortschritte gebündelt, höchstens etwa einmal pro Sekunde.
    private func announce() {
        guard !isUpdateScheduled else { return }
        isUpdateScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, lastUpdate + 1.2 - CACurrentMediaTime())) { [weak self] in
            guard let self else { return }
            self.isUpdateScheduled = false
            self.lastUpdate = CACurrentMediaTime()
            self.onUpdate?()
        }
    }

    func asset(for item: PhotoItem) -> PHAsset? {
        index.asset(item.id) ?? PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject
    }

    /// Außerhalb der App kamen Aufnahmen dazu oder verschwanden. Beim Abgleich mit iCloud geschieht das oft hintereinander.
    private func libraryChanged(removed: Set<String>, hasNew: Bool) {
        let isRelevant = hasNew || items.contains { removed.contains($0.id) }
        if isRelevant {
            let wait = lastLoad + loadPause - CACurrentMediaTime()
            guard wait > 0 else {
                onExternalChange?()
                return
            }
            guard !isReloadScheduled else { return }
            isReloadScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                self?.isReloadScheduled = false
                self?.onExternalChange?()
            }
        } else {
            // Nur die eigenen Löschungen: Die Liste stimmt schon, es fehlen die neuen Positionen.
            let known = lastLoad
            Task { [weak self] in
                let fresh = await Task.detached(priority: .utility) { Self.freshIndex() }.value
                guard let self, self.lastLoad == known else { return }
                self.index = fresh
            }
        }
    }

    /// Die App geht in den Hintergrund oder kommt zurück.
    func setPaused(_ paused: Bool) {
        crashGuard.setPaused(paused)
        if paused { facts.save(after: 0) }
    }

    // MARK: Farben und Größen im Hintergrund

    private func analyse() async {
        if crashGuard.begin("farben") {
            await findColors()
            guard !Task.isCancelled else { return crashGuard.abandon("farben") }
            crashGuard.end("farben")
        }
        if crashGuard.begin("groessen") {
            await measureSizes()
            guard !Task.isCancelled else { return crashGuard.abandon("groessen") }
            crashGuard.end("groessen")
        }
    }

    private struct ColorJob: Sendable {
        var key: Int
        var ids: [String]
    }

    private func findColors() async {
        let batch = 8
        var position = 0
        while position < months.count {
            let part = months[position...].prefix(batch), above = months[..<position].suffix(2).compactMap(\.color)
            position += batch
            let jobs = part.map { stack -> ColorJob in
                guard case .month(let key) = stack.kind else { return ColorJob(key: 0, ids: []) }
                let step = max(1, stack.items.count / 14)
                return ColorJob(key: key, ids: stride(from: 0, to: stack.items.count, by: step).prefix(14).map { stack.items[$0].id })
            }
            guard jobs.contains(where: { !$0.ids.isEmpty && facts.colors[$0.key] == nil && !colorless.contains($0.key) }) else { continue }

            let index = self.index
            let readings = await Task.detached(priority: .utility) {
                jobs.map { job -> Palette.Reading? in
                    autoreleasepool {
                        let grids = index.assets(job.ids).values.compactMap { PixelGrid.load($0, columns: 16, rows: 20) }
                        return grids.isEmpty ? nil : Palette.read(rgba: grids.flatMap(\.rgba))
                    }
                }
            }.value
            guard !Task.isCancelled else { return }
            let colors = Palette.strata(readings.map { $0 ?? Palette.Reading(peaks: [], colorfulness: 0) }, above: above)
            for (number, job) in jobs.enumerated() where !job.ids.isEmpty && facts.colors[job.key] == nil {
                // Liegen von einem Monat noch keine Bilder auf dem iPhone, behält er vorerst die Farbe seiner Jahreszeit.
                if readings[number] == nil { colorless.insert(job.key) } else { facts.colors[job.key] = colors[number] }
            }
            for stack in months { if case .month(let key) = stack.kind, let known = facts.colors[key] { stack.color = known } }
            facts.save()
            announce()
        }
    }

    /// Liest die echten Dateigrößen, Videos zuerst. Das läuft bewusst gemächlich, damit das iPhone nicht ins Schwitzen kommt.
    private func measureSizes() async {
        let open = items.filter { !$0.isMeasured }
        guard !open.isEmpty else { return }
        let pending = open.filter(\.isVideo) + open.filter { !$0.isVideo }
        for start in stride(from: 0, to: pending.count, by: 60) {
            let chunk = Array(pending[start..<min(start + 60, pending.count)]), ids = chunk.map(\.id), index = self.index
            let sizes = await Task.detached(priority: .utility) {
                autoreleasepool { index.assets(ids).mapValues { asset in autoreleasepool { Self.fileSize(of: asset) ?? 0 } } }
            }.value
            guard !Task.isCancelled else { return }
            for item in chunk {
                item.isMeasured = true
                guard let size = sizes[item.id], size > 0 else { continue }
                item.bytes = size
                facts.sizes[item.key] = size
            }
            facts.save()
            announce()
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        specials = specials.map { $0.kind == .large ? Stacks.largest(items) : $0 }
        announce()
    }

    /// Tatsächlicher Speicherbedarf einer Aufnahme samt Live-Video und Bearbeitungen.
    /// Dafür gibt es keine offizielle Schnittstelle. Darum wird erst geprüft, ob es den Wert gibt.
    nonisolated static func fileSize(of asset: PHAsset) -> Int64? {
        let resources = PHAssetResource.assetResources(for: asset)
        let isReadable = PHAssetResource.instancesRespond(to: NSSelectorFromString("fileSize"))
            || class_getInstanceVariable(PHAssetResource.self, "_fileSize") != nil
        guard isReadable, !resources.isEmpty else { return nil }
        return resources.reduce(Int64(0)) { $0 + (($1.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0) }
    }

    // MARK: Bilder

    /// Liefert erst eine schnelle, dann eine scharfe Fassung.
    @discardableResult
    func image(for item: PhotoItem, pixels: CGSize, fill: Bool, handler: @escaping (_ image: UIImage, _ isFinal: Bool) -> Void) -> PHImageRequestID? {
        guard let asset = asset(for: item) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return manager.requestImage(for: asset, targetSize: pixels, contentMode: fill ? .aspectFill : .aspectFit, options: options) { image, info in
            guard let image else { return }
            handler(image, (info?[PHImageResultIsDegradedKey] as? Bool) != true)
        }
    }

    func cancel(_ request: PHImageRequestID?) {
        if let request { manager.cancelImageRequest(request) }
    }

    func playerItem(for item: PhotoItem, handler: @escaping @MainActor (AVPlayerItem) -> Void) {
        guard item.isVideo, let asset = asset(for: item) else { return }
        let options = PHVideoRequestOptions()
        options.deliveryMode = .automatic
        options.isNetworkAccessAllowed = true
        manager.requestPlayerItem(forVideo: asset, options: options) { playerItem, _ in
            guard let playerItem else { return }
            DispatchQueue.main.async { handler(playerItem) }
        }
    }

    private struct GridJob: @unchecked Sendable {
        var item: PhotoItem
        var asset: PHAsset
    }

    /// Winzige Fassungen der Fotos für Umgebungslicht, Schwebeteilchen und Finale
    func pixelGrids(for items: [PhotoItem], columns: Int, rows: Int) async -> [PhotoItem: PixelGrid] {
        let jobs = items.compactMap { item in asset(for: item).map { GridJob(item: item, asset: $0) } }
        return await Task.detached(priority: .userInitiated) {
            var result: [PhotoItem: PixelGrid] = [:]
            for job in jobs { result[job.item] = PixelGrid.load(job.asset, columns: columns, rows: rows) }
            return result
        }.value
    }

    // MARK: Löschen

    enum DeletionResult { case deleted([PhotoItem]), cancelled, failed(String) }

    /// Übergibt die Aufnahmen an iOS. Das System fragt selbst noch einmal nach und verschiebt sie dann nach „Zuletzt gelöscht“.
    func delete(_ doomed: [PhotoItem]) async -> DeletionResult {
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: doomed.map(\.id), options: nil)
        var allowed: [PHAsset] = []
        assets.enumerateObjects { asset, _, _ in if asset.canPerform(.delete) { allowed.append(asset) } }
        guard !allowed.isEmpty else { return .failed("Diese Aufnahmen lassen sich auf dem iPhone nicht löschen.") }
        let request = AssetBox(assets: allowed)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(request.assets as NSArray) }
        } catch {
            if (error as NSError).code == PHPhotosError.userCancelled.rawValue { return .cancelled }
            return .failed(error.localizedDescription)
        }
        let ids = Set(allowed.map(\.localIdentifier))
        let deleted = doomed.filter { ids.contains($0.id) }
        ledger.recordDeletion(of: deleted)
        let gone = Set(deleted)
        items.removeAll { gone.contains($0) }
        return .deleted(deleted)
    }

    private struct AssetBox: @unchecked Sendable { var assets: [PHAsset] }

    /// Macht aus sortierten Aufnahmen wieder offene.
    func reopen(_ stack: Stack) {
        for item in stack.items where item.verdict == .keep { ledger.set(.open, for: item) }
    }

    var marked: [PhotoItem] { items.filter { $0.verdict == .drop } }
}

/// Alle Aufnahmen der Mediathek mit ihrer Position. Unveränderlich und darum auf jedem Thread benutzbar.
struct AssetIndex: @unchecked Sendable {
    var fetch: PHFetchResult<PHAsset>?
    var positions: [String: Int] = [:]

    func asset(_ id: String) -> PHAsset? {
        guard let fetch, let position = positions[id], position < fetch.count else { return nil }
        let asset = fetch.object(at: position)
        return asset.localIdentifier == id ? asset : nil
    }

    /// Mehrere Aufnahmen auf einmal. Was nicht an seinem Platz liegt, wird mit einer einzigen Anfrage nachgeholt.
    func assets(_ ids: [String]) -> [String: PHAsset] {
        var result: [String: PHAsset] = [:]
        for id in ids { result[id] = asset(id) }
        let missing = ids.filter { result[$0] == nil }
        if !missing.isEmpty {
            PHAsset.fetchAssets(withLocalIdentifiers: missing, options: nil).enumerateObjects { asset, _, _ in result[asset.localIdentifier] = asset }
        }
        return result
    }
}

/// Beobachtet die Mediathek abseits der Oberfläche. Dass iOS Vorschaubilder nachlädt oder Bilder untersucht, ist unwichtig:
/// Gemeldet werden nur Zu- und Abgänge, gesammelt über anderthalb Sekunden.
private final class LibraryWatcher: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let queue = DispatchQueue(label: "lichtung.watcher", qos: .utility)
    private let report: @Sendable (_ removed: Set<String>, _ hasNew: Bool) -> Void
    private var fetch: PHFetchResult<PHAsset>?
    private var removed = Set<String>()
    private var hasNew = false
    private var isScheduled = false

    init(report: @escaping @Sendable (_ removed: Set<String>, _ hasNew: Bool) -> Void) { self.report = report }

    private struct Box<Value>: @unchecked Sendable { var value: Value }

    func watch(_ fetch: PHFetchResult<PHAsset>) {
        let box = Box(value: fetch)
        queue.async { self.fetch = box.value }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        let box = Box(value: changeInstance)
        queue.async { autoreleasepool { self.compare(box.value) } }
    }

    private func compare(_ change: PHChange) {
        guard let fetch, let details = change.changeDetails(for: fetch) else { return }
        self.fetch = details.fetchResultAfterChanges
        let isNew = !details.hasIncrementalChanges || !details.insertedObjects.isEmpty
        guard isNew || !details.removedObjects.isEmpty else { return }
        hasNew = hasNew || isNew
        for asset in details.removedObjects { removed.insert(asset.localIdentifier) }
        guard !isScheduled else { return }
        isScheduled = true
        queue.asyncAfter(deadline: .now() + 1.5) {
            let removed = self.removed, hasNew = self.hasNew
            self.removed = []
            self.hasNew = false
            self.isScheduled = false
            DispatchQueue.main.async { self.report(removed, hasNew) }
        }
    }
}

/// Gemessene Größen und gewählte Farben, zwischen zwei Starts aufbewahrt
@MainActor
final class PhotoFacts {
    private struct File: Codable {
        var sizes: [String: Int64]
        var colors: [Int: Swatch]
    }

    var sizes: [String: Int64] = [:]
    var colors: [Int: Swatch] = [:]
    private let url: URL
    private let queue = DispatchQueue(label: "lichtung.facts", qos: .utility)
    private var isScheduled = false
    private var isDirty = false

    init() {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        url = folder.appendingPathComponent("fakten.plist")
        if let data = try? Data(contentsOf: url), let file = try? PropertyListDecoder().decode(File.self, from: data) {
            sizes = file.sizes
            colors = file.colors
        }
    }

    func save(after delay: Double = 6) {
        isDirty = isDirty || delay > 0
        guard delay > 0 else { return write() }
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.isScheduled = false
            self?.write()
        }
    }

    private func write() {
        guard isDirty else { return }
        isDirty = false
        let file = File(sizes: sizes, colors: colors), url = url
        queue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let data = try? encoder.encode(file) { try? data.write(to: url, options: .atomic) }
        }
    }
}
