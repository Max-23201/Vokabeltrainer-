import AVFoundation
import Photos
import UIKit
import XCTest
@testable import Lichtung

/// Belastungsprobe mit einer riesigen Mediathek. Läuft nur, wenn `MENGE` gesetzt ist, denn das Füllen dauert Minuten.
/// Eine kleine Menge legt stattdessen vor allem Sonderfälle an: Panoramen, winzige Bilder, 48 Megapixel, kaputte Datumsangaben.
final class MengenTests: XCTestCase {
    private var amount = 0

    override func setUpWithError() throws {
        amount = Int(ProcessInfo.processInfo.environment["MENGE"] ?? "") ?? 0
        try XCTSkipIf(amount == 0, "Nur mit MENGE=…")
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { throw CocoaError(.fileReadNoPermission) }
        executionTimeAllowance = amount > 1000 ? 1500 : 600
    }

    private func report(_ text: String) { print("MESSUNG \(text)") }

    private static func picture(_ index: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 120, height: 160)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.5) { context in
            UIColor(hue: CGFloat(index % 24) / 24, saturation: 0.8, brightness: 0.9, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: CGFloat(index % 7) / 7, saturation: 0.6, brightness: 0.5, alpha: 1).setFill()
            context.fill(CGRect(x: index % 60, y: index % 90, width: 60, height: 70))
        }
    }

    private static func picture(width: Int, height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.6) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width / 2, height: size.height / 3))
        }
    }

    private static func video() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("klein.mp4")
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 120])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<10 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 160, 120, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData, writer.status == .writing { try await Task.sleep(nanoseconds: 5_000_000) }
            guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            if let buffer { adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        return url
    }

    /// Legt Fotos und Videos aus 17 Jahren an, dazu einige mit kaputten Datumsangaben.
    func test1Fuellen() async throws {
        let begin = Date(), newest = Date()
        let pictures = (0..<120).map(Self.picture), clip = try await Self.video()
        let special = amount > 1000 ? [] : [(8064, 6048), (16_000, 3800), (1000, 16_000), (1, 1), (3, 4000)].map { Self.picture(width: $0, height: $1) }
        // Jahr 0 und Jahr 1: Mit dem Tag null füllen manche Programme eine fehlende Angabe.
        let odd = [-62_167_219_200.0, -62_135_596_800, -62_169_984_000, -62_135_769_600, -62_170_000_000, -90_000_000_000, -2_208_988_800, 0, 7_258_118_400]
        report("Bilder und Video bereit nach \(Int(Date().timeIntervalSince(begin))) s")
        // Bei der kleinen Menge kommen alle Sonderfälle zu den vorhandenen Testfotos hinzu.
        var done = special.isEmpty ? PHAsset.fetchAssets(with: nil).count : 0
        while done < amount, Date().timeIntervalSince(begin) < 1080 {
            let start = done, end = min(done + 400, amount)
            try await PHPhotoLibrary.shared().performChanges {
                for index in start..<end {
                    let request = PHAssetCreationRequest.forAsset()
                    if index >= 20, index - 20 < special.count {
                        request.addResource(with: .photo, data: special[index - 20], options: nil)
                    } else if index % 8 == 3 {
                        request.addResource(with: .video, fileURL: clip, options: nil)
                    } else {
                        request.addResource(with: .photo, data: pictures[index % pictures.count], options: nil)
                    }
                    let age = pow(Double(index) / Double(self.amount), 1.5) * 17 * 365 * 86400
                    request.creationDate = index % 1500 < odd.count ? Date(timeIntervalSince1970: odd[index % 1500]) : newest.addingTimeInterval(-age)
                }
            }
            done = end
            if done % 2000 == 0 { report("\(done) nach \(Int(Date().timeIntervalSince(begin))) s") }
        }
        report("gefüllt: \(PHAsset.fetchAssets(with: nil).count) Aufnahmen in \(Int(Date().timeIntervalSince(begin))) s")
    }

    private static func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_000_000
    }

    /// Misst, wie lange die Oberfläche höchstens stillsteht und wie viel Speicher die App belegt.
    private final class Watch: @unchecked Sendable {
        private let lock = NSLock()
        private var stall = 0.0, blocked = 0.0, memory = 0.0, isRunning = true
        init() {
            Thread.detachNewThread { [self] in
                while lock.withLock({ isRunning }) {
                    let start = CACurrentMediaTime(), gate = DispatchSemaphore(value: 0)
                    DispatchQueue.main.async { gate.signal() }
                    gate.wait()
                    let wait = CACurrentMediaTime() - start, size = MengenTests.footprint()
                    lock.withLock {
                        stall = max(stall, wait)
                        if wait > 0.1 { blocked += wait }
                        memory = max(memory, size)
                    }
                    usleep(20_000)
                }
            }
        }
        func read() -> String {
            lock.withLock {
                defer { stall = 0; blocked = 0; memory = 0 }
                return String(format: "längster Stillstand %.2f s, blockiert %.1f s, Speicher %.0f MB", stall, blocked, memory)
            }
        }
        func stop() { lock.withLock { isRunning = false } }
    }

    @MainActor
    func test2Laden() async throws {
        let watch = Watch()
        report("Start: Speicher \(Int(Self.footprint())) MB, Aufnahmen \(PHAsset.fetchAssets(with: nil).count)")
        let library = PhotoLibrary()
        var updates = 0
        library.onUpdate = { updates += 1 }
        var start = Date()
        await library.reload()
        report(String(format: "geladen: %d in %.1f s, %d Monate, ", library.items.count, Date().timeIntervalSince(start), library.months.count) + watch.read())
        XCTAssertGreaterThan(library.items.count, amount * 8 / 10)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10, "Das Laden dauert zu lange")

        start = Date()
        for round in 1...4 {
            try await Task.sleep(nanoseconds: 15_000_000_000)
            report("nach \(round * 15) s: gemessen \(library.items.filter(\.isMeasured).count), Aktualisierungen \(updates), " + watch.read())
        }

        // Ein Abgleich mit iCloud meldet laufend Änderungen.
        let some = PHAsset.fetchAssets(with: nil)
        for index in 0..<120 {
            let asset = some.object(at: index * 7 % max(1, some.count))
            try? await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).isFavorite.toggle()
                if index % 10 == 0 { PHAssetCreationRequest.forAsset().addResource(with: .photo, data: Self.picture(index), options: nil) }
            }
        }
        report("nach 120 Änderungen: " + watch.read())
        for round in 1...3 {
            try await Task.sleep(nanoseconds: 15_000_000_000)
            report("danach \(round * 15) s: Aktualisierungen \(updates), " + watch.read())
        }

        // Doppelte von null an suchen. Das Beenden der App durch die Tests davor zählt sonst als Absturz.
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("abbruch-") { UserDefaults.standard.removeObject(forKey: key) }
        try? FileManager.default.removeItem(at: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("fingerabdruecke.dat"))
        let finder = DuplicateFinder(library: library), photos = library.items.filter { !$0.isVideo }.count
        start = Date()
        finder.start()
        // Die App, in der dieser Test läuft, sucht sonst gleichzeitig.
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        (window?.rootViewController as? RootViewController)?.finder.isResting = true
        var most = 0, reportAt = 0.0
        while Date().timeIntervalSince(start) < 1200, finder.phase != .finished {
            try await Task.sleep(nanoseconds: 500_000_000)
            let grouped = finder.groups.reduce(0) { $0 + $1.items.count }, passed = Date().timeIntervalSince(start)
            // Gruppen dürfen wachsen und sich vereinen, aber nicht zwischendurch verschwinden.
            XCTAssertGreaterThanOrEqual(grouped, most * 9 / 10, "Gruppen verschwinden während der Suche")
            most = max(most, grouped)
            guard passed >= reportAt || finder.phase == .finished else { continue }
            reportAt = passed + 30
            report("Doppelte nach \(Int(passed)) s: \(finder.phase), Gruppen \(finder.groups.count) mit \(grouped) von \(photos) Fotos, " + watch.read())
        }
        if amount <= 6000 { XCTAssertEqual(finder.phase, .finished, "Die Suche nach Doppelten wird nicht fertig") }
        watch.stop()
    }
}
