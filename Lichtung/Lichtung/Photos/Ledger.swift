import Foundation

/// Merkt sich, was schon entschieden ist. Vorgemerktes überlebt damit auch einen Neustart der App.
final class Ledger {
    struct State: Codable, Equatable {
        var kept: Set<String> = []
        var marked: Set<String> = []
        var freedCount = 0
        var freedBytes: Int64 = 0
    }

    private(set) var state: State
    private let url: URL?
    private let queue = DispatchQueue(label: "lichtung.ledger", qos: .utility)
    private var isDirty = false

    /// Ohne Adresse lebt das Buch nur im Speicher (für Tests).
    init(url: URL?) {
        self.url = url
        if let url, let data = try? Data(contentsOf: url), let saved = try? PropertyListDecoder().decode(State.self, from: data) {
            state = saved
        } else {
            state = State()
        }
    }

    static var defaultURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("entscheidungen.plist")
    }

    func verdict(for key: String) -> Verdict {
        if state.marked.contains(key) { return .drop }
        return state.kept.contains(key) ? .keep : .open
    }

    func set(_ verdict: Verdict, for item: PhotoItem) {
        item.verdict = verdict
        state.kept.remove(item.key)
        state.marked.remove(item.key)
        switch verdict {
        case .open: break
        case .keep: state.kept.insert(item.key)
        case .drop: state.marked.insert(item.key)
        }
        scheduleSave()
    }

    /// Überträgt gespeicherte Entscheidungen auf frisch geladene Fotos und vergisst, was es nicht mehr gibt.
    /// Bei eingeschränktem Zugriff bleibt alles gespeichert, weil fehlende Fotos dann nur ausgeblendet sein können.
    func apply(to items: [PhotoItem], prune: Bool) {
        for item in items { item.verdict = verdict(for: item.key) }
        guard prune, !items.isEmpty else { return }
        let known = Set(items.map(\.key))
        let kept = state.kept.intersection(known), marked = state.marked.intersection(known)
        guard kept.count != state.kept.count || marked.count != state.marked.count else { return }
        state.kept = kept
        state.marked = marked
        scheduleSave()
    }

    func recordDeletion(of items: [PhotoItem]) {
        for item in items { state.marked.remove(item.key) }
        state.freedCount += items.count
        state.freedBytes += items.totalBytes
        save()
    }

    private func scheduleSave() {
        guard !isDirty else { return }
        isDirty = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.isDirty else { return }
            self.save()
        }
    }

    func save() {
        isDirty = false
        guard let url else { return }
        let snapshot = state
        queue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            if let data = try? encoder.encode(snapshot) { try? data.write(to: url, options: .atomic) }
        }
    }

    /// Wartet, bis alles auf der Platte ist
    func flush() {
        save()
        queue.sync {}
    }
}
