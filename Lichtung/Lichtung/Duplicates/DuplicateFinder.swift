import Photos
import UIKit

/// Sucht im Hintergrund nach doppelten Fotos und hält die gefundenen Gruppen bereit.
@MainActor
final class DuplicateFinder {
    enum Phase: Equatable {
        case idle
        case searching(done: Int, total: Int)
        case finished
    }

    private(set) var phase = Phase.idle
    /// neueste zuerst
    private(set) var groups: [DuplicateGroup] = []
    var onChange: (() -> Void)?

    private let library: PhotoLibrary
    private let store = FingerprintStore()
    private let crashGuard = CrashGuard()
    private var clusters: [[PhotoItem]] = []
    /// Von Hand entschieden: Kennung → bleibt
    private var choices: [String: Bool] = [:]
    /// Seit der letzten Suche gelöscht
    private var gone = Set<String>()
    private var search: Task<Void, Never>?
    /// Während gewischt wird, ruht die Suche. Das iPhone hat dann anderes zu tun.
    var isResting = false

    init(library: PhotoLibrary) { self.library = library }

    /// Alles, was über die jeweils behaltenen Aufnahmen hinausgeht
    var doomed: [PhotoItem] { groups.flatMap(\.doomed) }

    // MARK: Suche

    /// Beginnt mit der Suche, falls sie nicht schon läuft oder fertig ist.
    func start() {
        guard phase == .idle, !library.items.isEmpty else { return }
        restart()
    }

    /// Die Mediathek wurde neu gelesen. Alle Aufnahmen sind jetzt neue Objekte.
    func libraryReloaded() {
        guard phase != .idle else { return }
        let fresh = Dictionary(library.items.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        clusters = clusters.map { $0.compactMap { fresh[$0.key] } }.filter { $0.count > 1 }
        gone = []
        arrange()
        restart()
    }

    private func restart() {
        let previous = search
        previous?.cancel()
        phase = .searching(done: 0, total: library.items.count)
        search = Task { [weak self] in
            await previous?.value
            await self?.run()
        }
    }

    private func run() async {
        await store.load()
        guard !Task.isCancelled else { return }
        let photos = library.items.filter { !$0.isVideo }, total = photos.count
        guard crashGuard.begin("doppelte") else {
            // Nach zwei Abbrüchen zeigt die App nur, was sie schon weiß.
            let prints = store.prints
            clusters = await Task.detached(priority: .utility) { Duplicates.clusters(photos, prints: prints) }.value
            return finish()
        }
        let near = Duplicates.neighbours(photos)
        // Was von früher bekannt ist, erscheint sofort.
        var position = 0, lastCompared = -Double.infinity, pause = 2.5
        while position < total {
            var part: [PhotoItem] = []
            while position < total, part.count < 48 {
                let item = photos[position], known = store.prints[item.key]
                position += 1
                if known == nil || (known?.isSketched == false && near.contains(item.key)) { part.append(item) }
            }
            if !part.isEmpty {
                let found = await Self.inspect(part.map(\.id), in: library.index) { asset in
                    ShotReader.fingerprint(of: asset, describes: near.contains(String(asset.localIdentifier.prefix(36))))
                }
                guard !Task.isCancelled else { return crashGuard.abandon("doppelte") }
                for item in part {
                    guard var print = found[item.id] else { continue }
                    print.shot = store.prints[item.key]?.shot
                    store.prints[item.key] = print
                }
                store.save()
                await cool()
            }
            phase = .searching(done: position, total: total)
            // Neue Gruppen erscheinen schon während der Suche.
            if position >= total || CACurrentMediaTime() - lastCompared > pause {
                // Je mehr Fotos bekannt sind, desto länger dauert der Vergleich. Dann kommt er seltener.
                pause = max(2.5, await compare(photos) * 8)
                guard !Task.isCancelled else { return crashGuard.abandon("doppelte") }
                lastCompared = CACurrentMediaTime()
            } else {
                onChange?()
            }
        }
        crashGuard.end("doppelte")
        finish()
    }

    private func finish() {
        guard !Task.isCancelled else { return }
        phase = .finished
        store.save(after: 0)
        arrange()
    }

    /// Bildet Gruppen aus allen schon untersuchten Fotos und bewertet sie. Liefert, wie lange das Vergleichen gedauert hat.
    private func compare(_ photos: [PhotoItem]) async -> Double {
        let prints = store.prints, start = CACurrentMediaTime()
        let found = await Task.detached(priority: .utility) { Duplicates.clusters(photos, prints: prints) }.value
        let duration = CACurrentMediaTime() - start
        guard !Task.isCancelled else { return duration }
        clusters = found
        arrange()
        let open = found.joined().filter { store.prints[$0.key]?.shot == nil }
        for start in stride(from: 0, to: open.count, by: 24) {
            let part = open[start..<min(start + 24, open.count)]
            let shots = await Self.inspect(part.map(\.id), in: library.index) { ShotReader.shot(of: $0) }
            guard !Task.isCancelled else { return duration }
            for item in part { store.prints[item.key]?.shot = shots[item.id] ?? Shot() }
            store.save()
            arrange()
            await cool()
        }
        return duration
    }

    /// Wird das iPhone warm, macht die Suche längere Pausen.
    private func cool() async {
        let isHot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        try? await Task.sleep(nanoseconds: isHot ? 1_500_000_000 : 8_000_000)
        while isResting, !Task.isCancelled { try? await Task.sleep(nanoseconds: 300_000_000) }
    }

    private struct Box<Value>: @unchecked Sendable { var value: Value }

    /// Untersucht mehrere Fotos gleichzeitig abseits des Hauptthreads.
    private static func inspect<Value: Sendable>(_ ids: [String], in index: AssetIndex, _ work: @escaping @Sendable (PHAsset) -> Value?) async -> [String: Value] {
        await Task.detached(priority: .utility) {
            let assets = Box(value: index.assets(ids)), workers = max(1, min(3, ProcessInfo.processInfo.activeProcessorCount - 2))
            return await withTaskGroup(of: [String: Value].self) { group in
                for worker in 0..<workers {
                    group.addTask {
                        var result: [String: Value] = [:]
                        for number in stride(from: worker, to: ids.count, by: workers) {
                            if let asset = assets.value[ids[number]], let value = work(asset) { result[ids[number]] = value }
                        }
                        return result
                    }
                }
                var all: [String: Value] = [:]
                for await part in group { all.merge(part) { $1 } }
                return all
            }
        }.value
    }

    // MARK: Gruppen

    /// Baut die sichtbaren Gruppen neu auf. Noch nicht bewertete Fotos fehlen darin zunächst.
    /// So wachsen Gruppen während der Suche, statt zu verschwinden und wiederzukommen.
    func arrange() {
        groups = clusters.compactMap { cluster in
            let items = cluster.filter { !gone.contains($0.key) && $0.verdict != .drop && store.prints[$0.key]?.shot != nil }
            guard items.count > 1, !library.ledger.areSeparate(items) else { return nil }
            return Duplicates.group(items, prints: store.prints, choices: choices)
        }
        onChange?()
    }

    private func change(_ id: String, _ body: (inout DuplicateGroup) -> Void) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        body(&groups[index])
        for item in groups[index].items { choices[item.key] = groups[index].kept.contains(item) }
        onChange?()
    }

    func setKept(_ isKept: Bool, _ item: PhotoItem, in id: String) {
        change(id) { group in
            guard let own = group.items.first(where: { $0.key == item.key }) else { return }
            if isKept { group.kept.insert(own) } else { group.kept.remove(own) }
        }
    }

    func keepOnly(_ item: PhotoItem, in id: String) {
        change(id) { group in if let own = group.items.first(where: { $0.key == item.key }) { group.kept = [own] } }
    }

    /// Alle Fotos dieser Gruppe sollen bleiben. Sie taucht nicht wieder auf.
    func separate(_ id: String) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        library.ledger.separate(group.items)
        arrange()
    }

    /// Diese Aufnahmen sind gelöscht.
    func removed(_ items: [PhotoItem]) {
        let keys = Set(items.map(\.key))
        gone.formUnion(keys)
        // Was nach dem Löschen übrig ist, hat jemand bewusst behalten.
        for group in groups where group.items.contains(where: { keys.contains($0.key) }) && group.doomed.allSatisfy({ keys.contains($0.key) }) {
            let rest = group.items.filter { !keys.contains($0.key) }
            if rest.count > 1 { library.ledger.separate(rest) }
        }
        arrange()
    }

    /// Die App geht in den Hintergrund oder kommt zurück.
    func setPaused(_ paused: Bool) {
        crashGuard.setPaused(paused)
        if paused { store.save(after: 0) }
    }
}

/// Alle bekannten Fingerabdrücke
@MainActor
private final class FingerprintStore {
    var prints: [String: Fingerprint] = [:]
    private let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("fingerabdruecke.dat")
    private let queue = DispatchQueue(label: "lichtung.fingerprints", qos: .utility)
    private var isLoaded = false
    private var isDirty = false
    private var isScheduled = false

    func load() async {
        guard !isLoaded else { return }
        let url = url
        let saved = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: url)).map(FingerprintFile.decode) ?? [:] }.value
        guard !isLoaded else { return }
        isLoaded = true
        prints = saved
    }

    /// Schreibt höchstens alle 20 Sekunden, mit `after: 0` sofort.
    func save(after delay: Double = 20) {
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
        let prints = prints, url = url
        queue.async { try? FingerprintFile.encode(prints).write(to: url, options: .atomic) }
    }
}
