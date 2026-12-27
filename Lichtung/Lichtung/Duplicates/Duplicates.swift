import Foundation

/// Mehrere Aufnahmen vom selben Motiv
struct DuplicateGroup: Identifiable {
    /// Warum die erste Aufnahme vorgeschlagen wird
    enum Reason: Equatable {
        case favorite, faces, sharpness, resolution, size, equal

        var text: String {
            switch self {
            case .favorite: return "dein Favorit"
            case .faces: return "beste Gesichter"
            case .sharpness: return "am schärfsten"
            case .resolution: return "höchste Auflösung"
            case .size: return "beste Qualität"
            case .equal: return "alle gleich gut"
            }
        }
    }

    let id: String
    /// Die beste Aufnahme steht vorn, der Rest folgt nach Güte.
    var items: [PhotoItem]
    var reason: Reason
    /// Was bleibt. Alles andere ist überflüssig.
    var kept: Set<PhotoItem>

    var best: PhotoItem { items[0] }
    var doomed: [PhotoItem] { items.filter { !kept.contains($0) } }
    /// Neueste Aufnahme der Gruppe
    var date: Date { items.reduce(.distantPast) { max($0, $1.date) } }
}

/// Findet Aufnahmen, die dasselbe zeigen: Serien von derselben Szene und Kopien irgendwo in der Mediathek.
enum Duplicates {
    /// So lange nacheinander aufgenommene Fotos können eine Serie sein.
    static let window: TimeInterval = 120

    /// Bis 1 gilt ein Paar als dieselbe Szene.
    static func closeness(_ a: Fingerprint, _ b: Fingerprint, seconds: TimeInterval) -> Double {
        let isBurst = seconds <= 4
        let difference = a.layoutDistance(to: b, ignoringExposure: true), layout = difference / (isBurst ? 20 : 14)
        guard let motif = a.sketchDistance(to: b) else { return layout }
        // Die Beschreibung des Motivs erkennt eine Szene auch dann wieder, wenn sich die Kamera bewegt hat.
        // Gemessen: dieselbe Szene meist unter 0,65, fremde Motive ab 1,05. Apfel und Orange vor gleichem Hintergrund liegen bei 0,5.
        // Allein entscheidet das Motiv deshalb nie: Auch die Bildaufteilung muss ungefähr stimmen.
        let byMotif = max(motif / (isBurst ? 0.72 : 0.58), difference / (isBurst ? 58 : 48))
        return min(byMotif, max(layout * 1.4, motif / 0.95))
    }

    /// Dasselbe Foto, höchstens verkleinert oder neu gepackt, zum Beispiel aus einem Chat gesichert
    static func isCopy(_ a: (item: PhotoItem, print: Fingerprint), _ b: (item: PhotoItem, print: Fingerprint)) -> Bool {
        let shapeA = Double(a.item.width) / Double(a.item.height), shapeB = Double(b.item.width) / Double(b.item.height)
        guard abs(shapeA / shapeB - 1) < 0.03 else { return false }
        let difference = (a.print.hash ^ b.print.hash).nonzeroBitCount
        if a.item.isScreenshot || b.item.isScreenshot {
            // Bildschirmfotos ähneln sich oft, obwohl etwas anderes darauf steht. Hier zählt nur eine echte Kopie.
            return difference == 0 && a.item.width == b.item.width && a.item.height == b.item.height
                && a.item.isMeasured && b.item.isMeasured && a.item.bytes == b.item.bytes
                && a.print.layoutDistance(to: b.print, ignoringExposure: false) < 0.5
        }
        guard min(a.print.contrast, b.print.contrast) >= 7 else { return false }
        return difference <= 4 && a.print.layoutDistance(to: b.print, ignoringExposure: false) <= 4.5
    }

    /// `items` muss absteigend nach Datum sortiert sein. Videos und Aufnahmen ohne Fingerabdruck bleiben außen vor.
    static func clusters(_ items: [PhotoItem], prints: [String: Fingerprint]) -> [[PhotoItem]] {
        var photos: [(item: PhotoItem, print: Fingerprint)] = []
        photos.reserveCapacity(items.count)
        for item in items where !item.isVideo { if let print = prints[item.key] { photos.append((item, print)) } }

        var parent = Array(photos.indices)
        func root(_ index: Int) -> Int {
            var i = index
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        // Die neueste Aufnahme vertritt ihre Gruppe.
        func join(_ a: Int, _ b: Int) {
            let x = root(a), y = root(b)
            if x < y { parent[y] = x } else { parent[x] = y }
        }

        // Serien: Jede Aufnahme wird mit den sechs vorherigen verglichen und muss auch zur ersten der Gruppe passen.
        for i in photos.indices.dropFirst() where !photos[i].item.isScreenshot && photos[i].item.date >= Stacks.firstPhoto {
            var best = (index: -1, closeness: 1.0)
            for j in stride(from: i - 1, through: max(0, i - 6), by: -1) {
                let seconds = photos[j].item.date.timeIntervalSince(photos[i].item.date)
                if seconds > window { break }
                guard !photos[j].item.isScreenshot else { continue }
                let near = closeness(photos[i].print, photos[j].print, seconds: seconds)
                if near <= best.closeness { best = (j, near) }
            }
            guard best.index >= 0 else { continue }
            let first = root(best.index)
            if first == best.index || closeness(photos[i].print, photos[first].print, seconds: 0) <= 1.25 { join(i, best.index) }
        }

        // Kopien: Stimmen vier von 64 Stellen nicht, ist mindestens einer von fünf Abschnitten gleich.
        var buckets: [UInt64: [Int]] = [:]
        for i in photos.indices {
            for part in 0..<5 {
                let key = UInt64(part) << 32 | (photos[i].print.hash >> UInt64(part * 13) & 0x1FFF)
                for j in buckets[key, default: []].suffix(60) where root(i) != root(j) && isCopy(photos[i], photos[j]) { join(i, j) }
                buckets[key, default: []].append(i)
            }
        }

        var groups: [Int: [PhotoItem]] = [:]
        for i in photos.indices { groups[root(i), default: []].append(photos[i].item) }
        return groups.filter { $0.value.count > 1 }.sorted { $0.key < $1.key }.map(\.value)
    }

    /// Fotos, die einen Nachbarn in der Zeit haben. Nur für sie lohnt sich die aufwendige Beschreibung des Motivs.
    static func neighbours(_ items: [PhotoItem]) -> Set<String> {
        var result = Set<String>()
        var last: PhotoItem?
        for item in items where !item.isVideo && !item.isScreenshot && item.date >= Stacks.firstPhoto {
            if let last, last.date.timeIntervalSince(item.date) <= window {
                result.insert(last.key)
                result.insert(item.key)
            }
            last = item
        }
        return result
    }

    // MARK: Die beste Aufnahme

    private struct Merit {
        var item: PhotoItem
        var resolution = 0.0
        var sharpness = 0.0
        var faces = 0.0
        var size = 0.0
        var favorite = 0.0
        var total: Double { resolution + sharpness + faces + size + favorite }
    }

    /// Ordnet eine Gruppe nach Güte und begründet, warum die erste Aufnahme vorn liegt.
    static func rank(_ items: [PhotoItem], prints: [String: Fingerprint]) -> (items: [PhotoItem], reason: DuplicateGroup.Reason) {
        let shots = items.map { prints[$0.key]?.shot ?? Shot() }
        let pixels = items.map { Double($0.width) * Double($0.height) }, mostPixels = pixels.max() ?? 1
        let mostBytes = Double(max(1, items.map(\.bytes).max() ?? 1))
        // Verglichen wird die Schärfe nur, wenn alle Fotos in derselben Größe vorlagen.
        let sides = Set(shots.map(\.side)), isComparable = sides.count == 1 && sides.first != 0
        // Sind auf allen Fotos Gesichter, zählt deren Schärfe statt der des Hintergrunds.
        let edges = shots.map { Double(shots.allSatisfy { $0.faceSharpness > 0 } ? $0.faceSharpness : $0.sharpness) }, sharpest = edges.max() ?? 0
        let mostFaces = Double(shots.map(\.faces).max() ?? 0), bestFaces = Double(shots.map(\.faceScore).max() ?? 0)

        var merits = items.indices.map { i -> Merit in
            var merit = Merit(item: items[i])
            merit.resolution = 0.28 * clamp(log2(pixels[i] / mostPixels), -3, 0)
            if isComparable, sharpest > 0 { merit.sharpness = 0.30 * clamp(log2(max(1e-6, edges[i] / sharpest)), -3, 0) }
            if mostFaces > 0 {
                merit.faces = 1.5 * (Double(shots[i].faceScore) - bestFaces) - 0.5 * (mostFaces - Double(shots[i].faces)) / mostFaces
            }
            merit.size = 0.05 * clamp(log2(max(1, Double(items[i].bytes)) / mostBytes), -3, 0)
            merit.favorite = items[i].isFavorite ? 5 : 0
            return merit
        }
        // Bei Gleichstand gewinnt die ältere Aufnahme, denn sie ist eher das Original.
        merits.sort { abs($0.total - $1.total) > 1e-9 ? $0.total > $1.total : $0.item.date < $1.item.date }
        guard let first = merits.first else { return (items, .equal) }

        let others = Double(max(1, merits.count - 1))
        func lead(_ path: KeyPath<Merit, Double>) -> Double {
            first[keyPath: path] - merits.dropFirst().reduce(0) { $0 + $1[keyPath: path] } / others
        }
        let leads: [(DuplicateGroup.Reason, Double)] = [
            (.favorite, lead(\.favorite)), (.faces, lead(\.faces)), (.sharpness, lead(\.sharpness)),
            (.resolution, lead(\.resolution)), (.size, lead(\.size)),
        ]
        let top = leads.max { $0.1 < $1.1 } ?? (.equal, 0)
        return (merits.map(\.item), top.1 > 0.012 ? top.0 : .equal)
    }

    /// `choices`: was von Hand anders entschieden wurde (Kennung → bleibt)
    static func group(_ cluster: [PhotoItem], prints: [String: Fingerprint], choices: [String: Bool]) -> DuplicateGroup {
        let ranked = rank(cluster, prints: prints)
        // Favoriten schlägt die App nie zum Löschen vor.
        let kept = ranked.items.enumerated().filter { choices[$1.key] ?? ($0 == 0 || $1.isFavorite) }.map(\.element)
        return DuplicateGroup(id: cluster[0].key, items: ranked.items, reason: ranked.reason, kept: Set(kept))
    }
}
