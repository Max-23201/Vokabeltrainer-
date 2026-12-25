import Metal
import UIKit

/// Hält die Texturen der Fotos bereit, die auf der Bühne liegen oder gleich drankommen.
@MainActor
final class TextureStore {
    private final class Entry {
        var texture: MTLTexture?
        var request: Int32?
        var isFinal = false
        var isLarge = false
        /// Zählt Anfragen, damit ein spätes Bild kein neueres überschreibt
        var generation = 0
    }

    private var entries: [String: Entry] = [:]
    private let library: PhotoLibrary
    private let queue = DispatchQueue(label: "lichtung.textures", qos: .userInitiated, attributes: .concurrent)
    var renderer: DustRenderer?
    var onLoad: (() -> Void)?

    init(library: PhotoLibrary) { self.library = library }

    func texture(for item: PhotoItem) -> MTLTexture? { entries[item.id]?.texture }

    /// `large` lädt eine höhere Auflösung für das Vergrößern mit zwei Fingern.
    func load(_ item: PhotoItem, pixels: CGSize, large: Bool = false) {
        guard renderer != nil else { return }
        let entry = entries[item.id] ?? Entry()
        if entries[item.id] != nil, !large || entry.isLarge { return }
        entries[item.id] = entry
        entry.isLarge = entry.isLarge || large
        entry.generation += 1
        let generation = entry.generation
        entry.request = library.image(for: item, pixels: pixels, fill: false) { [weak self] image, isFinal in
            MainActor.assumeIsolated { self?.receive(image, isFinal: isFinal, for: item.id, generation: generation) }
        }
    }

    private struct Box: @unchecked Sendable { var texture: MTLTexture? }

    private func receive(_ image: UIImage, isFinal: Bool, for id: String, generation: Int) {
        guard let renderer, let entry = entries[id], entry.generation == generation else { return }
        // Beim Nachladen in hoher Auflösung nicht erst wieder unscharf werden
        if entry.isLarge, !isFinal, entry.texture != nil { return }
        queue.async {
            let box = Box(texture: renderer.makeTexture(from: image))
            DispatchQueue.main.async { [weak self] in
                guard let self, let entry = self.entries[id], entry.generation == generation, let texture = box.texture else { return }
                if entry.isFinal && !isFinal { return }
                entry.texture = texture
                entry.isFinal = isFinal
                self.onLoad?()
            }
        }
    }

    /// Gibt alles frei, was nicht mehr gebraucht wird.
    func keep(only items: [PhotoItem]) {
        let wanted = Set(items.map(\.id))
        for (id, entry) in entries where !wanted.contains(id) {
            library.cancel(entry.request)
            entries[id] = nil
        }
    }
}
