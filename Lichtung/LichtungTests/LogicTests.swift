import XCTest
@testable import Lichtung

private var utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
}()

private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private var serial = 0
private func photo(_ when: Date, mb: Double = 3, video: Bool = false, screenshot: Bool = false) -> PhotoItem {
    serial += 1
    let id = String(format: "%08d-0000-0000-0000-000000000000/L0/001", serial)
    return PhotoItem(id: id, date: when, width: 3024, height: 4032, duration: video ? 12 : 0, isVideo: video,
                     isScreenshot: screenshot, bytes: Int64(mb * 1_000_000))
}

final class StacksTests: XCTestCase {
    func testMonateWerdenLueckenlosAufgeteilt() {
        let items = [
            photo(date(2026, 12, 31, 23, 59)), photo(date(2026, 12, 1, 0, 0)),
            photo(date(2026, 11, 30, 23, 59)), photo(date(2026, 3, 29, 3, 30)), photo(date(2025, 12, 24)),
        ]
        let months = Stacks.months(items, calendar: utc)
        XCTAssertEqual(months.map(\.label), ["DEZEMBER", "NOVEMBER", "MÄRZ", "DEZEMBER"])
        XCTAssertEqual(months.map(\.items.count), [2, 1, 1, 1])
        XCTAssertEqual(months.flatMap(\.items), items)
        XCTAssertEqual(months[0].name, "Dezember 2026")

        let years = Stacks.years(months)
        XCTAssertEqual(years.map(\.number), [2026, 2025])
        XCTAssertEqual(years.map(\.months.count), [3, 1])
        XCTAssertEqual(years.reduce(0) { $0 + $1.tally.count }, items.count)
    }

    func testAnDiesemTagFindetNurFruehereJahre() {
        let items = [
            photo(date(2026, 12, 24)), photo(date(2025, 12, 24, 23, 59)), photo(date(2025, 12, 24, 0, 0)),
            photo(date(2025, 12, 23, 23, 59)), photo(date(2023, 12, 24)), photo(date(2019, 12, 25)),
        ]
        let found = Stacks.today(items, now: date(2026, 12, 24, 9), calendar: utc)
        XCTAssertEqual(found, [items[1], items[2], items[4]])
    }

    func testSchalttagTrifftNurSchalttage() {
        let items = [photo(date(2027, 3, 1)), photo(date(2024, 2, 29)), photo(date(2023, 3, 1))]
        XCTAssertEqual(Stacks.today(items, now: date(2028, 2, 29), calendar: utc), [items[1]])
    }

    func testBesondereStapelErscheinenNurMitInhalt() {
        let items = [photo(date(2026, 12, 24), mb: 1), photo(date(2026, 12, 20), mb: 9, video: true), photo(date(2026, 5, 1), mb: 4)]
        let stacks = Stacks.special(items, now: date(2026, 12, 25), calendar: utc) { $0 }
        XCTAssertEqual(stacks.map(\.label), ["NEU", "ZUFALL", "VIDEOS", "GROSS"])
        XCTAssertEqual(stacks.last?.items, [items[1], items[2], items[0]])
    }

    func testLeereMediathek() {
        XCTAssertTrue(Stacks.months([], calendar: utc).isEmpty)
        XCTAssertTrue(Stacks.special([], now: Date(), calendar: utc).isEmpty)
    }

    func testAufnahmenOhneBrauchbaresDatumBekommenEinenEigenenStapel() {
        let items = [photo(date(2026, 12, 24)), photo(date(1904, 1, 1)), photo(.distantPast), photo(Date(timeIntervalSince1970: -62_167_219_200)), photo(Date(timeIntervalSince1970: -62_169_984_000))]
        let months = Stacks.months(items, calendar: utc)
        XCTAssertEqual(months.map(\.label), ["DEZEMBER", "JANUAR", "OHNE DATUM"])
        XCTAssertEqual(months.flatMap(\.items), items)
        XCTAssertEqual(Stacks.years(months).map(\.number), [2026, 1904], "Aufnahmen ohne Datum gehören zu keinem Jahr")
        XCTAssertEqual(Format.moment(.distantPast), "Ohne Datum")
        XCTAssertEqual(Stacks.today(items, now: date(2026, 1, 1), calendar: utc), [items[1]])
    }

    func testKaputteAngabenZumVideo() {
        for duration in [Double.nan, .infinity, -5, 1e300] {
            let item = PhotoItem(id: "x", date: Date(), width: 4000, height: 3000, duration: duration, isVideo: true)
            XCTAssertGreaterThan(item.bytes, 0)
            XCTAssertTrue(item.duration.isFinite)
        }
    }

    /// Zwanzig Jahre, 23.000 Aufnahmen: Jede landet in genau einem Stapel, und das geht schnell.
    func testRiesigeMediathek() {
        let now = date(2026, 12, 26)
        var items: [PhotoItem] = []
        for i in 0..<23_000 {
            let age = Double((i * 7919) % 23_000) * 27_400, isVideo = i % 8 == 0
            let when = i % 900 == 0 ? Date.distantPast : now.addingTimeInterval(-age)
            items.append(PhotoItem(id: "\(i)", date: when, width: 4032, height: 3024, duration: isVideo ? 20 : 0, isVideo: isVideo, isScreenshot: i % 9 == 0))
        }
        items.sort { $0.date > $1.date }
        let start = Date()
        let months = Stacks.months(items, calendar: utc), special = Stacks.special(items, now: now, calendar: utc)
        let tallies = months.map(\.items.tally)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        XCTAssertEqual(months.flatMap(\.items), items)
        XCTAssertEqual(Set(months.map(\.kind)).count, months.count)
        XCTAssertGreaterThan(months.count, 200)
        XCTAssertEqual(tallies.reduce(0) { $0 + $1.count }, items.count)
        XCTAssertEqual(tallies.reduce(0) { $0 + $1.bytes }, items.totalBytes)
        XCTAssertEqual(special.map(\.label), ["HEUTE", "NEU", "ZUFALL", "SCREENS", "VIDEOS", "GROSS"])
    }
}

final class CrashGuardTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "lichtung.tests.crashguard"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    /// Jede neue Instanz steht für einen neuen Start der App.
    private func launch(_ version: String = "2") -> CrashGuard { CrashGuard(defaults: defaults, version: version) }

    func testNachZweiAbstuerzenPausiertDieArbeitEinenTag() {
        let now = Date()
        XCTAssertTrue(launch().begin("farben", now: now))
        XCTAssertTrue(launch().begin("farben", now: now))
        XCTAssertFalse(launch().begin("farben", now: now))
        XCTAssertFalse(launch().begin("farben", now: now.addingTimeInterval(3600)))
        XCTAssertTrue(launch().begin("groessen", now: now), "Andere Arbeiten laufen weiter")
        XCTAssertTrue(launch("3").begin("farben", now: now), "Eine neue Version versucht es wieder")
        XCTAssertTrue(launch().begin("farben", now: now.addingTimeInterval(90_000)))
    }

    func testFertigAbgebrochenOderImHintergrundBeendetIstKeinAbsturz() {
        for _ in 0..<6 {
            let done = launch()
            XCTAssertTrue(done.begin("farben"))
            done.end("farben")
            let cancelled = launch()
            XCTAssertTrue(cancelled.begin("farben"))
            cancelled.abandon("farben")
            let paused = launch()
            XCTAssertTrue(paused.begin("farben"))
            paused.setPaused(true)
        }
    }
}

final class LedgerTests: XCTestCase {
    func testEntscheidungenUeberlebenEinenNeustart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let a = photo(date(2026, 1, 3)), b = photo(date(2026, 1, 2)), c = photo(date(2026, 1, 1))
        let first = Ledger(url: url)
        first.set(.keep, for: a)
        first.set(.drop, for: b)
        first.set(.drop, for: c)
        first.set(.open, for: c)
        first.flush()

        let second = Ledger(url: url)
        [a, b, c].forEach { $0.verdict = .open }
        second.apply(to: [a, b, c], prune: true)
        XCTAssertEqual([a, b, c].map(\.verdict), [.keep, .drop, .open])
    }

    func testVerschwundeneFotosWerdenVergessen() {
        let a = photo(date(2026, 1, 3)), b = photo(date(2026, 1, 2))
        let ledger = Ledger(url: nil)
        ledger.set(.keep, for: a)
        ledger.set(.drop, for: b)
        ledger.apply(to: [a], prune: false)
        XCTAssertEqual(ledger.state.marked.count, 1, "Bei eingeschränktem Zugriff bleibt alles gespeichert")
        ledger.apply(to: [a], prune: true)
        XCTAssertEqual(ledger.state.marked.count, 0)
        XCTAssertEqual(ledger.state.kept, [a.key])
    }

    func testEineEntscheidungErsetztDieAndere() {
        let a = photo(date(2026, 1, 3))
        let ledger = Ledger(url: nil)
        ledger.set(.drop, for: a)
        ledger.set(.keep, for: a)
        XCTAssertEqual(ledger.verdict(for: a.key), .keep)
        XCTAssertTrue(ledger.state.marked.isEmpty)
    }

    func testGeloeschtesWirdGezaehlt() {
        let a = photo(date(2026, 1, 3), mb: 2.5), b = photo(date(2026, 1, 2), mb: 1.5)
        let ledger = Ledger(url: nil)
        [a, b].forEach { ledger.set(.drop, for: $0) }
        ledger.recordDeletion(of: [a, b])
        XCTAssertEqual(ledger.state.freedCount, 2)
        XCTAssertEqual(ledger.state.freedBytes, 4_000_000)
        XCTAssertTrue(ledger.state.marked.isEmpty)
    }
}

/// Ein künstliches Motiv aus weichen Farbflächen. `shift` verschiebt den Bildausschnitt, `gain` ändert die Belichtung.
private func scene(_ seed: Int, shift: Double = 0, gain: Double = 1, noise: Int = 0) -> [UInt8] {
    var state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1
    func random() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
    let blobs = (0..<7).map { _ in (x: random(), y: random(), size: 0.12 + random() * 0.25, color: SIMD3(random(), random(), random()) * 220) }
    let ground = SIMD3(random(), random(), random()) * 160
    var pixels: [UInt8] = []
    for y in 0..<Fingerprint.rows {
        for x in 0..<Fingerprint.columns {
            let u = Double(x) / Double(Fingerprint.columns) + shift, v = Double(y) / Double(Fingerprint.rows) + shift / 2
            var color = ground
            for blob in blobs {
                let d = ((u - blob.x) * (u - blob.x) + (v - blob.y) * (v - blob.y)).squareRoot()
                color += (blob.color - color) * smooth(1.4 - d / blob.size)
            }
            for k in 0..<3 { pixels.append(UInt8(clamp(color[k] * gain + (noise > 0 ? random() * Double(noise) : 0), 0, 255))) }
            pixels.append(255)
        }
    }
    return pixels
}

final class DuplicatesTests: XCTestCase {
    private var prints: [String: Fingerprint] = [:]

    private func add(_ when: Date, _ rgba: [UInt8], mb: Double = 3, screenshot: Bool = false, shot: Shot? = nil) -> PhotoItem {
        let item = photo(when, mb: mb, screenshot: screenshot)
        prints[item.key] = Fingerprint(rgba: rgba)
        prints[item.key]?.shot = shot
        return item
    }

    private func clusters(_ items: [PhotoItem]) -> [[PhotoItem]] { Duplicates.clusters(items.sorted { $0.date > $1.date }, prints: prints) }

    func testHundUndFamilieBleibenGetrennteGruppen() {
        let start = date(2026, 10, 12, 15)
        let dogs = (0..<10).map { add(start.addingTimeInterval(Double($0) * 6), scene(1, shift: Double($0 % 3) * 0.012, gain: 1 + Double($0 % 2) * 0.05)) }
        let family = (0..<11).map { add(start.addingTimeInterval(90 + Double($0) * 5), scene(2, shift: Double($0 % 4) * 0.010)) }
        let single = add(start.addingTimeInterval(300), scene(3))
        let found = clusters(dogs + family + [single])
        XCTAssertEqual(found.map { Set($0) }, [Set(family), Set(dogs)])
    }

    func testDieselbeSzeneAnEinemAnderenTagIstNichtDoppelt() {
        let a = add(date(2026, 5, 1), scene(4)), b = add(date(2026, 5, 8), scene(4, shift: 0.03, gain: 1.05))
        XCTAssertTrue(clusters([a, b]).isEmpty)
    }

    func testKopienWerdenUeberallGefunden() {
        let original = add(date(2024, 5, 1), scene(5)), copy = add(date(2026, 8, 3), scene(5, noise: 2), mb: 0.2)
        let others = (10..<40).map { add(date(2025, 1, 1).addingTimeInterval(Double($0) * 5000), scene($0)) }
        XCTAssertEqual(clusters([original, copy] + others).map { Set($0) }, [[original, copy]])
    }

    func testBildschirmfotosUndEinfarbigesSindKeineKopien() {
        let start = date(2026, 5, 1)
        let first = add(start, scene(6), mb: 1, screenshot: true), similar = add(start.addingTimeInterval(20), scene(6, noise: 1), mb: 1.2, screenshot: true)
        let same = add(start.addingTimeInterval(86400), scene(6), mb: 1, screenshot: true)
        let flat = [UInt8](repeating: 90, count: Fingerprint.columns * Fingerprint.rows * 4)
        let dark = add(date(2025, 1, 1), flat), alsoDark = add(date(2024, 1, 1), flat)
        XCTAssertEqual(clusters([first, similar, same, dark, alsoDark]).map { Set($0) }, [[first, same]])
    }

    func testGleicheBeschreibungAlleinMachtKeineSerie() {
        var first = Fingerprint(rgba: scene(1))!, second = Fingerprint(rgba: scene(2))!, moved = Fingerprint(rgba: scene(1, shift: 0.12))!
        XCTAssertGreaterThan(first.layoutDistance(to: second, ignoringExposure: true), 60)
        let values = (0..<768).map { Float(sin(Double($0) * 1.7)) }, other = (0..<768).map { Float(cos(Double($0 * $0) * 0.3)) }
        first.sketch = Fingerprint.sketch(of: values)
        second.sketch = first.sketch
        moved.sketch = Fingerprint.sketch(of: zip(values, other).map { $0 + 0.4 * $1 })
        XCTAssertGreaterThan(Duplicates.closeness(first, second, seconds: 2), 1, "Fällt die Bildanalyse aus, gälte sonst alles als doppelt")
        XCTAssertLessThan(Duplicates.closeness(first, moved, seconds: 30), 1, "Dieselbe Szene mit bewegter Kamera")
        moved.sketch = Fingerprint.sketch(of: other)
        XCTAssertGreaterThan(Duplicates.closeness(first, moved, seconds: 30), 1, "Ein anderes Motiv trotz ähnlicher Aufteilung")
    }

    func testVieleVerschiedeneFotosErgebenKeineGruppe() {
        let start = date(2026, 5, 1)
        XCTAssertTrue(clusters((100..<400).map { add(start.addingTimeInterval(Double($0) * 20), scene($0)) }).isEmpty)
    }

    func testDasBesteFotoStehtVorn() {
        let when = date(2026, 5, 1)
        func best(_ shots: [Shot]) -> (Int, DuplicateGroup.Reason) {
            let items = shots.enumerated().map { add(when.addingTimeInterval(Double($0)), scene(7), shot: $1) }
            let ranked = Duplicates.rank(items, prints: prints)
            XCTAssertEqual(Set(ranked.items), Set(items))
            return (items.firstIndex(of: ranked.items[0])!, ranked.reason)
        }
        let sharp = best([Shot(sharpness: 4, side: 640), Shot(sharpness: 11, side: 640), Shot(sharpness: 7, side: 640)])
        XCTAssertEqual(sharp.0, 1)
        XCTAssertEqual(sharp.1, .sharpness)
        // Alle schauen in die Kamera: Das zählt mehr als etwas Schärfe.
        let faces = best([Shot(sharpness: 11, side: 640, faces: 4, faceScore: 0.4), Shot(sharpness: 9, side: 640, faces: 4, faceScore: 0.8)])
        XCTAssertEqual(faces.0, 1)
        XCTAssertEqual(faces.1, .faces)
        XCTAssertEqual(best([Shot(sharpness: 9, side: 640, faces: 4, faceScore: 0.7), Shot(sharpness: 9, side: 640, faces: 3, faceScore: 0.75)]).0, 0, "Auf dem zweiten fehlt jemand")
        // Verwackelte Leute vor scharfem Hintergrund verlieren.
        XCTAssertEqual(best([Shot(sharpness: 12, side: 640, faces: 2, faceScore: 0.7, faceSharpness: 5), Shot(sharpness: 10, side: 640, faces: 2, faceScore: 0.7, faceSharpness: 11)]).0, 1)
        XCTAssertEqual(best([Shot(sharpness: 2, side: 160), Shot(sharpness: 9, side: 640)]).1, .equal, "Verschieden große Fassungen lassen sich nicht vergleichen")
        XCTAssertEqual(best([Shot(sharpness: .init(0), side: 640), Shot(sharpness: .init(0), side: 640)]).1, .equal)
    }

    func testFavoritenUndEigeneWahlBleiben() {
        let when = date(2026, 5, 1)
        var items = (0..<4).map { add(when.addingTimeInterval(Double(-$0)), scene(8), shot: Shot(sharpness: Float(10 - $0), side: 640)) }
        let favorite = PhotoItem(id: "liebling", date: when.addingTimeInterval(-9), width: 3024, height: 4032, isFavorite: true, bytes: 1)
        prints[favorite.key] = Fingerprint(rgba: scene(8))
        items.append(favorite)
        let group = Duplicates.group(items, prints: prints, choices: [:])
        XCTAssertEqual(group.best, favorite)
        XCTAssertEqual(group.doomed.count, 4)
        let chosen = Duplicates.group(items, prints: prints, choices: [items[2].key: true, favorite.key: false])
        XCTAssertEqual(chosen.kept, [items[2]])
        XCTAssertEqual(chosen.doomed.count, 4)
    }

    func testBlickInDieKameraZaehlt() {
        let looking = FaceLook(quality: 0.6, yaw: 0.05, pitch: 0, eyeOpening: 0.32, gaze: 0.03, area: 0.05)
        var blinking = looking, turned = looking
        blinking.eyeOpening = 0.08
        turned.yaw = 0.8
        XCTAssertGreaterThan(looking.score, blinking.score + 0.2)
        XCTAssertGreaterThan(looking.score, turned.score + 0.15)
        XCTAssertEqual(FaceLook.summary([looking, looking, FaceLook(area: 0.0002)]).count, 2, "Winzige Gesichter im Hintergrund zählen nicht")
        XCTAssertEqual(FaceLook.summary([]).count, 0)
    }

    func testVerdichteteBeschreibungBehaeltDieAbstaende() throws {
        var state: UInt64 = 88_172_645_463_325_252
        func random() -> Float {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Float(state % 2000) / 1000 - 1
        }
        func unit(_ v: [Float]) -> [Float] { let n = v.reduce(0) { $0 + $1 * $1 }.squareRoot(); return v.map { $0 / n } }
        let base = unit((0..<768).map { _ in random() })
        for strength in [Float(0.2), 0.5, 1, 3] {
            let other = unit(zip(base, unit((0..<768).map { _ in random() })).map { $0 + $1 * strength })
            let real = Double(zip(base, other).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot())
            var a = try XCTUnwrap(Fingerprint(rgba: scene(1))), b = a
            a.sketch = Fingerprint.sketch(of: base)
            b.sketch = Fingerprint.sketch(of: other)
            XCTAssertEqual(try XCTUnwrap(a.sketchDistance(to: b)), real, accuracy: max(0.05, real * 0.25))
        }
    }

    func testFingerabdrueckeUeberlebenEinenNeustart() throws {
        var all: [String: Fingerprint] = [:]
        for i in 0..<50 {
            var print = try XCTUnwrap(Fingerprint(rgba: scene(i)))
            print.isSketched = i % 2 == 0
            if i % 3 == 0 { print.sketch = (0..<Fingerprint.sketchLength).map { Int8($0 - 50) } }
            if i % 4 == 0 { print.shot = Shot(sharpness: 3.5, side: 640, faces: 2, faceScore: 0.7, faceSharpness: 9.5) }
            all[String(format: "%08d-0000-0000-0000-000000000000", i)] = print
        }
        let data = FingerprintFile.encode(all)
        XCTAssertEqual(FingerprintFile.decode(data), all)
        XCTAssertTrue(FingerprintFile.decode(data.dropLast(5)).isEmpty, "Eine beschädigte Datei wird verworfen")
        XCTAssertTrue(FingerprintFile.decode(Data()).isEmpty)
    }

    func testRiesigeMediathekWirdZuegigVerglichen() {
        let samples = (0..<300).map { Fingerprint(rgba: scene($0))! }, start = date(2026, 12, 1)
        var items: [PhotoItem] = []
        for i in 0..<23_000 {
            let item = PhotoItem(id: "m\(i)", date: start.addingTimeInterval(Double(-i) * 40), width: 4032, height: 3024, bytes: 3_000_000)
            var print = samples[(i / 3) % 300]
            // Jede Gruppe aus drei Fotos bekommt ein eigenes Muster, damit sie nicht als Kopie einer anderen gilt.
            print.hash = UInt64(i / 3) &* 0x9E37_79B9_7F4A_7C15
            prints[item.key] = print
            items.append(item)
        }
        let begin = Date()
        let found = Duplicates.clusters(items, prints: prints)
        let time = Date().timeIntervalSince(begin)
        XCTAssertEqual(found.count, 7667)
        XCTAssertLessThan(time, 12)
        print("23.000 Fotos verglichen in \(time) s")
    }

    func testAehnlicheFotosDuerfenAlleBleiben() {
        let a = photo(date(2026, 1, 3)), b = photo(date(2026, 1, 2)), c = photo(date(2026, 1, 1)), ledger = Ledger(url: nil)
        ledger.separate([a, b])
        XCTAssertTrue(ledger.areSeparate([a, b]))
        XCTAssertFalse(ledger.areSeparate([a, b, c]), "Kommt ein neues Foto dazu, erscheint die Gruppe wieder")
        ledger.recordDeletion(of: [a])
        XCTAssertFalse(ledger.areSeparate([a, b]))
    }

    /// Entscheidungen aus Version 1.1 müssen lesbar bleiben.
    func testAlteDateienBleibenLesbar() throws {
        struct Old: Codable { var kept: Set<String>, marked: Set<String>, freedCount: Int, freedBytes: Int64 }
        let data = try PropertyListEncoder().encode(Old(kept: ["a"], marked: ["b"], freedCount: 3, freedBytes: 9))
        let state = try PropertyListDecoder().decode(Ledger.State.self, from: data)
        XCTAssertEqual(state.kept, ["a"])
        XCTAssertEqual(state.marked, ["b"])
        XCTAssertNil(state.separate)
    }
}

final class FormatTests: XCTestCase {
    func testGroessen() {
        XCTAssertEqual(Format.size(5_210_000), "5,2 MB")
        XCTAssertEqual(Format.size(318_400_000), "318 MB")
        XCTAssertEqual(Format.size(999_600_000), "1 GB")
        XCTAssertEqual(Format.size(1_240_000_000), "1,2 GB")
        XCTAssertEqual(Format.size(1_000_000), "1 MB")
        XCTAssertEqual(Format.size(686_000), "686 KB")
        XCTAssertEqual(Format.size(120), "1 KB")
        XCTAssertEqual(Format.size(0), "0 MB")
    }

    func testAnzahl() {
        XCTAssertEqual(Format.count(1), "1 Foto")
        XCTAssertEqual(Format.count(1204), "1.204 Fotos")
        XCTAssertEqual(Format.count(2, videos: 2), "2 Videos")
        XCTAssertEqual(Format.count(7, videos: 2), "7 Aufnahmen")
    }

    func testDauer() {
        XCTAssertEqual(Format.duration(7.4), "0:07")
        XCTAssertEqual(Format.duration(754), "12:34")
        XCTAssertEqual(Format.duration(3725), "1:02:05")
    }
}

final class SpringTests: XCTestCase {
    func testFederKommtAnUndRuht() {
        var spring = Spring(0, stiffness: 210, damping: 25)
        spring.target = 1
        for _ in 0..<240 { spring.step(1.0 / 60) }
        XCTAssertEqual(spring.value, 1)
        XCTAssertTrue(spring.isAtRest)
    }

    func testFederBleibtBeiLangenPausenStabil() {
        var spring = Spring(0, stiffness: 320, damping: 11)
        spring.target = 100
        for _ in 0..<50 { spring.step(0.034) }
        XCTAssertLessThan(abs(spring.value - 100), 5)
    }
}

final class LensTests: XCTestCase {
    func testReihenfolgeBleibtErhalten() {
        for offset in [0.0, 40, 300, 2000, 3148] {
            let lens = Lens(height: 852, offset: offset, contentHeight: 4000, wobble: 44, isFlat: false)
            var last = -Double.infinity
            for y in stride(from: -900.0, through: 1800, by: 10) {
                let v = lens.map(y)
                XCTAssertGreaterThanOrEqual(v, last - 0.001, "offset \(offset), y \(y)")
                last = v
            }
        }
    }

    func testAmAnfangLiegtDerInhaltFlach() {
        let lens = Lens(height: 852, offset: 0, contentHeight: 4000, wobble: 0, isFlat: false)
        XCTAssertEqual(lens.map(0), 0, accuracy: 0.001)
        XCTAssertEqual(lens.map(426), 426, accuracy: 0.001)
    }

    func testOhneBewegungIstDieLinseAus() {
        let lens = Lens(height: 852, offset: 900, contentHeight: 4000, wobble: 30, isFlat: true)
        for y in [0.0, 100, 426, 852] { XCTAssertEqual(lens.map(y), y, accuracy: 0.001) }
    }
}

final class PaletteTests: XCTestCase {
    private func pixels(_ colors: [(UInt8, UInt8, UInt8)]) -> [UInt8] { colors.flatMap { [$0.0, $0.1, $0.2, 255] } }

    func testKraeftigerTonWirdErkannt() {
        let reading = Palette.read(rgba: pixels(Array(repeating: (30, 160, 200), count: 300) + Array(repeating: (120, 120, 120), count: 700)))
        XCTAssertEqual(reading.peaks.count, 1)
        XCTAssertEqual(reading.peaks[0].hue, 222, accuracy: 15)
        let color = Palette.strata([reading])[0]
        XCTAssertGreaterThan(color.c, 0.055)
        XCTAssertLessThan(color.c, 0.12, "Die Farben sollen ruhig bleiben")
    }

    func testGrauBleibtGrau() {
        let reading = Palette.read(rgba: pixels(Array(repeating: (128, 128, 128), count: 500)))
        XCTAssertLessThan(Palette.strata([reading])[0].c, 0.03)
    }

    func testNachbarnBleibenUnterscheidbar() {
        let blue = Palette.read(rgba: pixels(Array(repeating: (40, 90, 200), count: 400)))
        let colors = Palette.strata(Array(repeating: blue, count: 24))
        XCTAssertEqual(colors.count, 24)
        for (a, b) in zip(colors, colors.dropFirst()) { XCTAssertGreaterThan(a.distance(to: b), 0.04) }
    }

    func testFortsetzungBeachtetDieFarbenDarueber() {
        let blue = Palette.read(rgba: pixels(Array(repeating: (40, 90, 200), count: 400)))
        let first = Palette.strata([blue, blue, blue])
        let next = Palette.strata([blue], above: first)
        XCTAssertGreaterThan(next[0].distance(to: first[2]), 0.04)
    }

    func testFarbenLiegenImFarbraumUndTragenSchwarzeSchrift() {
        for hue in stride(from: 0.0, to: 360, by: 5) {
            let rgb = Swatch(l: 0.68, c: 0.12, h: hue).displayP3
            for v in [rgb.red, rgb.green, rgb.blue] { XCTAssertTrue((0...1).contains(v)) }
            func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            let luminance = 0.2290 * linear(rgb.red) + 0.6917 * linear(rgb.green) + 0.0793 * linear(rgb.blue)
            XCTAssertGreaterThan((luminance + 0.05) / (0.0033 + 0.05), 4.5, "Farbton \(hue)")
        }
    }
}

final class StretchTypeTests: XCTestCase {
    private var type: StretchType!

    override func setUpWithError() throws {
        #if os(Linux)
        let url = URL(fileURLWithPath: #filePath).resolvingSymlinksInPath().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Lichtung/Design/glyphs.json")
        type = try XCTUnwrap(StretchType(json: Data(contentsOf: url)))
        #else
        type = .shared
        #endif
    }

    func testSchriftFuelltJedesRechteckRandlos() {
        let sizes = [CGSize(width: 365, height: 90), CGSize(width: 365, height: 20), CGSize(width: 170, height: 48), CGSize(width: 365, height: 800)]
        for text in ["SEPTEMBER", "MÄRZ", "2026", "PLATZ", "BLEIBT", "318", "MB"] {
            for size in sizes {
                let rect = CGRect(origin: CGPoint(x: 14, y: 30), size: size)
                var low = CGPoint(x: 1e9, y: 1e9), high = CGPoint(x: -1e9, y: -1e9)
                type.outline(text, in: rect) { element in
                    guard case .move(let p) = element else {
                        if case .line(let p) = element { low.x = min(low.x, p.x); high.x = max(high.x, p.x); low.y = min(low.y, p.y); high.y = max(high.y, p.y) }
                        if case .quad(let p, _) = element { low.x = min(low.x, p.x); high.x = max(high.x, p.x); low.y = min(low.y, p.y); high.y = max(high.y, p.y) }
                        return
                    }
                    low.x = min(low.x, p.x); high.x = max(high.x, p.x); low.y = min(low.y, p.y); high.y = max(high.y, p.y)
                }
                XCTAssertEqual(low.x, rect.minX, accuracy: 2.5, "\(text) \(size)")
                XCTAssertEqual(high.x, rect.maxX, accuracy: 2.5, "\(text) \(size)")
                XCTAssertEqual(low.y, rect.minY, accuracy: rect.height * 0.03, "\(text) \(size)")
                XCTAssertEqual(high.y, rect.maxY, accuracy: rect.height * 0.03, "\(text) \(size)")
            }
        }
    }

    func testAlleBeschriftungenSindVorhanden() {
        let labels = Stacks.monthLabels + ["HEUTE", "NEU", "ZUFALL", "SCREENS", "VIDEOS", "GROSS", "OHNE DATUM", "MEHR FOTOS", "PLATZ", "FÜR NEUES", "EXTRAS", "HILFE", "LINKS", "RECHTS", "DOPPELTE", "34 %", "48 GRUPPEN", "ALLES EINMALIG", "VERSTANDEN", "WEG", "BLEIBT", "LÖSCHEN",
                                          "WEITER", "LOS", "EINSTELLUNGEN", "MEHR", "0123456789", "1,2 GB", "318 MB", "1.204"]
        for character in labels.joined() { XCTAssertTrue(type.contains(character), "\(character) fehlt") }
    }
}
