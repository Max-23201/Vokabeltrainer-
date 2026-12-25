import Photos
import UIKit

/// Zugang zur Mediathek des iPhones: laden, Größen lesen, Farben bestimmen, löschen.
@MainActor
final class PhotoLibrary: NSObject {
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

    private var fetch: PHFetchResult<PHAsset>?
    private var positions: [String: Int] = [:]
    private let manager = PHCachingImageManager()
    private let facts = PhotoFacts()
    private var analysis: Task<Void, Never>?
    private var indexing: Task<Void, Never>?
    private var isObserving = false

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
        var fetch: PHFetchResult<PHAsset>
        var items: [PhotoItem]
        var positions: [String: Int]
    }

    func reload() async {
        analysis?.cancel()
        let sizes = facts.sizes
        let snapshot = await Task.detached(priority: .userInitiated) { Self.load(sizes: sizes) }.value
        fetch = snapshot.fetch
        items = snapshot.items
        positions = snapshot.positions
        ledger.apply(to: items, prune: access == .full)
        regroup()
        if !isObserving {
            isObserving = true
            PHPhotoLibrary.shared().register(self)
        }
        analysis = Task { [weak self] in await self?.analyse() }
    }

    nonisolated private static func load(sizes: [String: Int64]) -> Snapshot {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = [.typeUserLibrary]
        let fetch = PHAsset.fetchAssets(with: options)
        var items: [PhotoItem] = []
        var positions: [String: Int] = [:]
        items.reserveCapacity(fetch.count)
        positions.reserveCapacity(fetch.count)
        fetch.enumerateObjects { asset, index, _ in
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            let item = PhotoItem(
                id: asset.localIdentifier,
                date: asset.creationDate ?? asset.modificationDate ?? Date(timeIntervalSince1970: 0),
                width: asset.pixelWidth,
                height: asset.pixelHeight,
                duration: asset.duration,
                isVideo: asset.mediaType == .video,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                isFavorite: asset.isFavorite,
                bytes: sizes[String(asset.localIdentifier.prefix(36))]
            )
            items.append(item)
            positions[item.id] = index
        }
        // Aufnahmen ohne Aufnahmedatum können aus der Reihe fallen.
        items.sort { $0.date > $1.date }
        return Snapshot(fetch: fetch, items: items, positions: positions)
    }

    nonisolated private static func positions(in snapshot: Snapshot) -> [String: Int] {
        var positions: [String: Int] = [:]
        positions.reserveCapacity(snapshot.fetch.count)
        snapshot.fetch.enumerateObjects { asset, index, _ in positions[asset.localIdentifier] = index }
        return positions
    }

    /// Bildet die Stapel neu. Bereits gewählte Farben bleiben.
    func regroup() {
        months = Stacks.months(items)
        for stack in months { if case .month(let key) = stack.kind, let known = facts.colors[key] { stack.color = known } }
        specials = Stacks.special(items, now: Date())
        onUpdate?()
    }

    func asset(for item: PhotoItem) -> PHAsset? {
        if let fetch, let position = positions[item.id], position < fetch.count {
            let asset = fetch.object(at: position)
            if asset.localIdentifier == item.id { return asset }
        }
        return PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject
    }

    // MARK: Farben und Größen im Hintergrund

    private func analyse() async {
        await findColors()
        await measureSizes()
    }

    private struct ColorJob: @unchecked Sendable {
        var key: Int
        var assets: [PHAsset]
    }

    private func findColors() async {
        let batch = 8
        var index = 0
        while index < months.count {
            let missing = months[index...].prefix(batch).filter { stack in
                guard case .month(let key) = stack.kind else { return false }
                return facts.colors[key] == nil
            }
            let above = months[..<index].suffix(2).compactMap(\.color)
            let start = index
            index += batch
            guard !missing.isEmpty else { continue }

            let jobs = months[start...].prefix(batch).map { stack -> ColorJob in
                let step = max(1, stack.items.count / 14)
                let sample = stride(from: 0, to: stack.items.count, by: step).prefix(14).compactMap { asset(for: stack.items[$0]) }
                guard case .month(let key) = stack.kind else { return ColorJob(key: 0, assets: []) }
                return ColorJob(key: key, assets: sample)
            }
            let readings = await Task.detached(priority: .utility) {
                jobs.map { job -> Palette.Reading? in
                    let grids = job.assets.compactMap { PixelGrid.load($0, columns: 16, rows: 20) }
                    return grids.isEmpty ? nil : Palette.read(rgba: grids.flatMap(\.rgba))
                }
            }.value
            guard !Task.isCancelled else { return }
            let colors = Palette.strata(readings.map { $0 ?? Palette.Reading(peaks: [], colorfulness: 0) }, above: above)
            // Liegen von einem Monat noch keine Bilder auf dem iPhone, behält er vorerst die Farbe seiner Jahreszeit.
            for (index, job) in jobs.enumerated() where readings[index] != nil && facts.colors[job.key] == nil { facts.colors[job.key] = colors[index] }
            for stack in months { if case .month(let key) = stack.kind, let known = facts.colors[key] { stack.color = known } }
            facts.save()
            onUpdate?()
        }
    }

    private struct SizeJob: @unchecked Sendable {
        var item: PhotoItem
        var asset: PHAsset
    }

    private func measureSizes() async {
        var pending = items.filter { !$0.isMeasured }[...]
        while !pending.isEmpty {
            let chunk = pending.prefix(80).compactMap { item in asset(for: item).map { SizeJob(item: item, asset: $0) } }
            pending = pending.dropFirst(80)
            let sizes = await Task.detached(priority: .utility) { chunk.map { Self.fileSize(of: $0.asset) } }.value
            guard !Task.isCancelled else { return }
            for (job, size) in zip(chunk, sizes) {
                job.item.isMeasured = true
                guard let size, size > 0 else { continue }
                job.item.bytes = size
                facts.sizes[job.item.key] = size
            }
            facts.save()
            onUpdate?()
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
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

    /// Winzige Fassungen der Fotos für Umgebungslicht, Schwebeteilchen und Finale
    func pixelGrids(for items: [PhotoItem], columns: Int, rows: Int) async -> [PhotoItem: PixelGrid] {
        let jobs = items.compactMap { item in asset(for: item).map { SizeJob(item: item, asset: $0) } }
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

extension PhotoLibrary: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in
            guard let self, let fetch = self.fetch, let details = changeInstance.changeDetails(for: fetch) else { return }
            let fresh = Snapshot(fetch: details.fetchResultAfterChanges, items: [], positions: [:])
            self.fetch = fresh.fetch
            self.positions = [:]
            self.indexing?.cancel()
            self.indexing = Task { [weak self] in
                let positions = await Task.detached(priority: .utility) { Self.positions(in: fresh) }.value
                if !Task.isCancelled, self?.fetch === fresh.fetch { self?.positions = positions }
            }
            // Nur Zu- und Abgänge zählen. Dass iOS Vorschaubilder nachlädt, ist unwichtig.
            let known = Set(self.items.map(\.id))
            let removed = details.removedObjects.contains { known.contains($0.localIdentifier) }
            if removed || !details.insertedObjects.isEmpty || !details.hasIncrementalChanges { self.onExternalChange?() }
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

    init() {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        url = folder.appendingPathComponent("fakten.plist")
        if let data = try? Data(contentsOf: url), let file = try? PropertyListDecoder().decode(File.self, from: data) {
            sizes = file.sizes
            colors = file.colors
        }
    }

    func save() {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            self.isScheduled = false
            let file = File(sizes: self.sizes, colors: self.colors), url = self.url
            self.queue.async {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                if let data = try? encoder.encode(file) { try? data.write(to: url, options: .atomic) }
            }
        }
    }
}
