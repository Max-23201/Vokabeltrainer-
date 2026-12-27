import XCTest

/// Einmal durch die ganze App, mit echten Fotos in der Mediathek des Simulators: ansehen, wischen, zurücknehmen, prüfen, löschen.
final class AblaufTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demoGezeigt", "YES", "-einfuehrungGezeigt", "YES", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: Double) { _ = XCTWaiter.wait(for: [expectation(description: "Pause")], timeout: seconds) }

    /// Tippt in der Zugriffsfrage von iOS auf den Knopf, dessen Beschriftung eines der Wörter enthält.
    private func answerPrompt(_ words: [String], snapshot: String? = nil, retry: XCUIElement? = nil) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let match = NSCompoundPredicate(orPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS[c] %@", $0) })
        let button = springboard.alerts.buttons.matching(match).firstMatch
        // Auf langsamen Rechnern geht der erste Tipp manchmal verloren.
        for _ in 0..<3 where !button.waitForExistence(timeout: 20) {
            if let retry, retry.exists, retry.isHittable { retry.tap() }
        }
        if !button.waitForExistence(timeout: 20) { snap("fehler-keine-zugriffsfrage") }
        XCTAssertTrue(button.exists, "iOS fragt nicht nach dem Zugriff")
        if let snapshot { snap(snapshot) }
        button.tap()
    }

    private let allow = ["full", "voll", "alle"]

    /// Linker der beiden Knöpfe am oberen Rand. Sein Wert nennt die Zahl der Aufnahmen.
    private var home: XCUIElement { app.buttons["modus-wischen"].firstMatch }

    /// Startet die App bis zur Übersicht. Beim ersten Mal wird der Zugriff auf die Fotos erlaubt.
    private func enter() {
        app.launch()
        let mark = home, start = app.buttons["los"].firstMatch
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if mark.exists, total() > 0 { return }
            if start.exists {
                pause(3)
                start.tap()
                answerPrompt(allow, retry: start)
                waitForHome()
                return
            }
            pause(0.5)
        }
        XCTFail("Die Übersicht erscheint nicht")
    }

    private func waitForHome() {
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            if home.exists, total() > 0, app.buttons["extras"].firstMatch.exists { return }
            pause(0.5)
        }
        XCTFail("Die Übersicht erscheint nicht")
    }

    private func number(in text: String?) -> Int { Int((text ?? "").filter(\.isNumber)) ?? -1 }

    /// Anzahl aus dem Wert „71 Aufnahmen, 188 MB“
    private func total() -> Int { number(in: (home.value as? String)?.components(separatedBy: ", ").first) }

    /// Rollt so weit, dass ein Band ganz zu sehen und antippbar ist.
    private func scroll(to element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) fehlt", file: file, line: line)
        let screen = app.windows.firstMatch.frame
        for _ in 0..<12 {
            let frame = element.frame
            if frame.midY > screen.height * 0.22, frame.midY < screen.height * 0.80 { return }
            let isBelow = frame.midY > screen.height * 0.5
            let from = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: isBelow ? 0.72 : 0.35))
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: isBelow ? -200 : 200)), withVelocity: .default, thenHoldForDuration: 0.1)
            pause(0.4)
        }
    }

    /// Klappt die Extras auf und öffnet einen Stapel daraus.
    private func openExtra(_ key: String) {
        let extras = app.buttons["extras"].firstMatch, stack = app.buttons[key].firstMatch
        if !stack.exists {
            scroll(to: extras)
            extras.tap()
            pause(1)
        }
        scroll(to: stack)
        stack.tap()
        XCTAssertTrue(app.images["foto"].firstMatch.waitForExistence(timeout: 30), "Die Bühne öffnet sich nicht")
    }

    /// Anteil kräftig gefärbter Punkte in einem Ausschnitt des Bildschirms (Angaben von 0 bis 1)
    private func colorShare(in area: CGRect) -> Double {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let frame = CGRect(x: area.minX * CGFloat(image.width), y: area.minY * CGFloat(image.height),
                           width: area.width * CGFloat(image.width), height: area.height * CGFloat(image.height))
        let width = 200, height = 200
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let part = image.cropping(to: frame),
              let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.interpolationQuality = .none
        context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        let strong = stride(from: 0, to: pixels.count, by: 4).filter { i in
            let channels = pixels[i..<i + 3]
            return Int(channels.max() ?? 0) - Int(channels.min() ?? 0) > 50
        }
        return Double(strong.count) / Double(width * height)
    }

    private func confirmDeletion(snapshot: String = "7-nachfrage") {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let names = ["Löschen", "Delete"]
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            for host in [springboard, app!] {
                for name in names {
                    let button = host.alerts.buttons[name].firstMatch
                    if button.exists {
                        pause(1)
                        snap(snapshot)
                        button.tap()
                        return
                    }
                }
            }
            pause(0.3)
        }
        snap("fehler-keine-nachfrage")
        XCTFail("iOS hat nicht nachgefragt")
    }

    func testAblauf() {
        enter()
        pause(6)
        snap("1-uebersicht")
        XCTAssertGreaterThan(colorShare(in: CGRect(x: 0, y: 0.18, width: 1, height: 0.3)), 0.02, "Die Jahre haben keine Farben")
        let before = total()
        XCTAssertGreaterThan(before, 5, "Es sind keine Fotos in der Mediathek")

        // Ein Jahr aufklappen, einen Monat öffnen und zurück
        let year = app.buttons["jahr-2026"].firstMatch, month = app.buttons["monat-\(2026 * 12 + 9)"].firstMatch
        XCTAssertFalse(month.exists, "Die Monate sind schon zu sehen, bevor das Jahr aufgeklappt ist")
        scroll(to: year)
        year.tap()
        XCTAssertTrue(month.waitForExistence(timeout: 10), "Das Jahr klappt nicht auf")
        pause(1.5)
        snap("2-jahr-offen")
        scroll(to: month)
        month.tap()
        let photo = app.images["foto"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "Die Bühne öffnet sich nicht")
        pause(1.5)
        app.buttons["zurueck"].tap()
        XCTAssertTrue(year.waitForExistence(timeout: 30))
        pause(1.5)
        scroll(to: year)
        year.tap()
        pause(1.2)
        XCTAssertFalse(month.exists, "Das Jahr klappt nicht zu")

        // Stapel „Neu“ aus den Extras öffnen
        openExtra("neu")
        pause(2)
        snap("3-buehne")

        // Links wischen, rechts wischen, zurücknehmen
        let center = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        center.press(forDuration: 0.02, thenDragTo: center.withOffset(CGVector(dx: -230, dy: -10)), withVelocity: .default, thenHoldForDuration: 0)
        pause(0.25)
        snap("4-zerfaellt")
        pause(1)
        let left = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        left.press(forDuration: 0.02, thenDragTo: left.withOffset(CGVector(dx: 230, dy: 0)), withVelocity: .default, thenHoldForDuration: 0)
        pause(1)
        app.buttons["rueckgaengig"].tap()
        pause(1.2)
        app.buttons["bleibt"].tap()
        pause(0.8)

        // Noch drei Fotos vormerken, dann zurück zur Übersicht
        for _ in 0..<3 {
            app.buttons["weg"].tap()
            pause(0.9)
        }
        snap("5-schwebeteilchen")
        app.buttons["zurueck"].tap()
        let review = app.buttons["pruefen"].firstMatch
        XCTAssertTrue(review.waitForExistence(timeout: 30), "Der rote Knopf fehlt")
        pause(1.5)
        snap("5-uebersicht-mit-vorgemerkten")

        // Prüfen: eines retten
        review.tap()
        let first = app.cells["kachel-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        pause(1.2)
        first.tap()
        pause(0.8)
        snap("6-pruefen")
        XCTAssertEqual(first.value as? String, "bleibt")

        // Löschen
        app.buttons["loeschen"].tap()
        confirmDeletion()
        let next = app.buttons["weiter"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 40), "Das Finale erscheint nicht")
        pause(1.2)
        snap("8-finale-staub")
        pause(3)
        snap("8-finale")
        XCTAssertGreaterThan(colorShare(in: CGRect(x: 0, y: 0.1, width: 1, height: 0.45)), 0.002, "Der Staub hat nicht die Farben der Fotos")
        next.tap()
        waitForHome()
        pause(2.5)
        snap("9-danach")
        XCTAssertEqual(total(), before - 3, "Es müssen genau die drei bestätigten Fotos fehlen")
    }

    func testVorgemerktesUeberlebtNeustart() {
        enter()
        pause(2)
        openExtra("zufall")
        pause(1)
        app.buttons["weg"].tap()
        pause(1.5)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["pruefen"].firstMatch.waitForExistence(timeout: 30), "Vorgemerktes ist nach dem Neustart weg")
    }

    func testVideoImStapel() {
        enter()
        pause(2)
        openExtra("videos")
        let video = app.images["foto"].firstMatch, sound = app.buttons["ton"].firstMatch
        XCTAssertTrue(sound.waitForExistence(timeout: 30), "Der Tonknopf fehlt")
        pause(2)
        snap("v-video")
        XCTAssertEqual(sound.value as? String, "aus", "Ein Video muss stumm beginnen")
        XCTAssertEqual(video.value as? String, "läuft")
        XCTAssertGreaterThan(motion(), 0.004, "Das Video bewegt sich nicht")

        sound.tap()
        expect(sound, "an", "Der Tonknopf schaltet den Ton nicht ein")
        pause(0.6)
        snap("v-ton")
        XCTAssertEqual(video.value as? String, "läuft", "Der Tonknopf darf das Video nicht anhalten")
        XCTAssertGreaterThan(motion(), 0.004, "Mit Ton bewegt sich das Video nicht mehr")

        video.tap()
        expect(video, "angehalten", "Antippen hält das Video nicht an")
        pause(1)
        snap("v-angehalten")
        XCTAssertLessThan(motion(), 0.001, "Das angehaltene Video bewegt sich noch")

        video.tap()
        expect(video, "läuft", "Antippen startet das Video nicht wieder")
        pause(0.8)
        XCTAssertGreaterThan(motion(), 0.004, "Das Video läuft nicht weiter")
        XCTAssertEqual(sound.value as? String, "an", "Anhalten darf den Ton nicht umschalten")

        sound.tap()
        expect(sound, "aus", "Der Tonknopf schaltet den Ton nicht aus")
        pause(0.8)
        XCTAssertGreaterThan(motion(), 0.004, "Stumm geschaltet läuft das Video nicht weiter")

        // Das nächste Video beginnt wieder von selbst und stumm.
        sound.tap()
        expect(sound, "an", "Der Tonknopf schaltet den Ton nicht wieder ein")
        app.buttons["bleibt"].tap()
        pause(3)
        snap("v-naechstes")
        XCTAssertTrue(sound.waitForExistence(timeout: 20), "Der Tonknopf fehlt beim zweiten Video")
        XCTAssertEqual(sound.value as? String, "aus", "Das nächste Video muss stumm beginnen")
        XCTAssertEqual(video.value as? String, "läuft")
        XCTAssertGreaterThan(motion(), 0.004, "Das zweite Video bewegt sich nicht")
    }

    private func expect(_ element: XCUIElement, _ value: String, _ message: String) {
        let done = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 10), .completed, message)
    }

    /// Wie stark sich die Bildmitte innerhalb einer Dreiviertelsekunde verändert (0 = gar nicht)
    private func motion() -> Double {
        let first = middle()
        pause(0.75)
        let second = middle()
        guard first.count == second.count, !first.isEmpty else { return 0 }
        return zip(first, second).reduce(0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(first.count) / 255
    }

    private func middle() -> [UInt8] {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        let width = Double(image.width), height = Double(image.height)
        guard let part = image.cropping(to: CGRect(x: width * 0.12, y: height * 0.32, width: width * 0.76, height: height * 0.3)) else { return [] }
        var pixels = [UInt8](repeating: 0, count: 96 * 96 * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 96 * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            context?.draw(part, in: CGRect(x: 0, y: 0, width: 96, height: 96))
        }
        return pixels
    }

    /// Übersicht, langes Scrollen und Öffnen, während die App im Hintergrund noch auswertet
    func testAusdauer() {
        enter()
        pause(2)
        snap("a-uebersicht")
        for _ in 0..<4 {
            app.swipeUp(velocity: .fast)
            pause(1)
        }
        snap("a-gescrollt")
        for _ in 0..<6 { app.swipeDown(velocity: .fast) }
        pause(2)
        openExtra("gross")
        pause(1)
        app.buttons["weg"].tap()
        pause(2)
        snap("a-buehne")
        app.buttons["zurueck"].tap()
        XCTAssertTrue(app.buttons["pruefen"].firstMatch.waitForExistence(timeout: 30), "Der rote Knopf fehlt")
        XCUIDevice.shared.press(.home)
        pause(3)
        app.activate()
        pause(3)
        snap("a-danach")

        // Auch die Liste der Doppelten und ein Vergleich müssen große Mengen aushalten.
        app.buttons["modus-doppelte"].firstMatch.tap()
        let compare = app.buttons["gruppe-0-vergleichen"].firstMatch
        XCTAssertTrue(compare.waitForExistence(timeout: 90), "Keine Gruppe gefunden")
        for _ in 0..<3 { app.swipeUp(velocity: .fast) }
        pause(1)
        snap("a-doppelte")
        for _ in 0..<5 { app.swipeDown(velocity: .fast) }
        pause(1)
        compare.tap()
        XCTAssertTrue(app.buttons["vergleich-zurueck"].firstMatch.waitForExistence(timeout: 30), "Der Vergleich öffnet sich nicht")
        pause(2)
        for _ in 0..<4 { app.swipeLeft(velocity: .fast) }
        pause(1)
        snap("a-vergleich")
        app.buttons["vergleich-zurueck"].firstMatch.tap()
        pause(1)
        XCTAssertEqual(app.state, .runningForeground, "Die App ist abgestürzt")
    }

    /// Der erste Start: Die App stellt sich vor, fragt nach den Fotos und zeigt sie dann.
    func testWillkommen() {
        app.launchArguments.replaceSubrange(2..<4, with: ["-einfuehrungGezeigt", "NO"])
        app.resetAuthorizationStatus(for: .photos)
        app.launch()
        let button = app.buttons["los"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60), "Der Willkommensbildschirm fehlt")
        pause(4)
        snap("0-willkommen")
        button.tap()
        answerPrompt(allow, snapshot: "0-zugriff")
        waitForHome()
        XCTAssertGreaterThan(total(), 5)

        // Die Einführung drängt sich nicht auf: Sie lässt sich mitmachen …
        let yes = app.buttons["einfuehrung-ja"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 20), "Das Angebot fehlt")
        pause(2)
        snap("0-angebot")
        yes.tap()
        let title = app.staticTexts["einfuehrung-titel"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(title.label, "Links ist weg.")
        pause(1.6)
        snap("0-einfuehrung-1")
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
        middle.press(forDuration: 0.02, thenDragTo: middle.withOffset(CGVector(dx: -170, dy: 0)), withVelocity: .default, thenHoldForDuration: 0)
        waitFor(title, "Rechts bleibt.")
        pause(1)
        snap("0-einfuehrung-2")
        middle.press(forDuration: 0.02, thenDragTo: middle.withOffset(CGVector(dx: 170, dy: 0)), withVelocity: .default, thenHoldForDuration: 0)
        waitFor(title, "Doppelte findet Lichtung.")
        snap("0-einfuehrung-3")
        pause(2)
        app.buttons["verstanden"].tap()
        waitForHome()
        XCTAssertFalse(yes.exists, "Das Angebot erscheint ein zweites Mal")
    }

    private func waitFor(_ element: XCUIElement, _ label: String) {
        let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 15), .completed, "„\(label)“ erscheint nicht")
    }

    /// … oder ablehnen, und mittendrin überspringen.
    func testEinfuehrungAblehnenUndUeberspringen() {
        app.launchArguments.replaceSubrange(2..<4, with: ["-einfuehrungGezeigt", "NO"])
        enter()
        let no = app.buttons["einfuehrung-nein"].firstMatch
        XCTAssertTrue(no.waitForExistence(timeout: 30), "Das Angebot fehlt")
        pause(2)
        no.tap()
        pause(1)
        XCTAssertFalse(no.exists, "Das Angebot bleibt nach „Nein danke“ stehen")
        let extras = app.buttons["extras"].firstMatch, help = app.buttons["hilfe"].firstMatch
        scroll(to: extras)
        extras.tap()
        pause(1)
        scroll(to: help)
        snap("0-extras")
        help.tap()
        let skip = app.buttons["ueberspringen"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 20), "Überspringen fehlt")
        pause(1)
        skip.tap()
        waitForHome()
    }

    /// Doppelte finden, vergleichen, eine Gruppe einzeln aufräumen, dann alle auf einmal
    func testDoppelte() {
        enter()
        pause(1)
        let before = total()
        app.buttons["modus-doppelte"].firstMatch.tap()
        let state = app.staticTexts["doppelte-stand"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 20), "Die Ansicht mit den Doppelten fehlt")
        pause(1)
        snap("d-1-suche")
        let deadline = Date().addingTimeInterval(200)
        while Date() < deadline, !state.label.contains("zu viel") { pause(1) }
        pause(1.5)
        snap("d-2-gruppen")
        XCTAssertTrue(state.label.contains("zu viel"), "Keine Doppelten gefunden: \(state.label)")
        let groups = number(in: state.label.components(separatedBy: ", ").first)
        XCTAssertGreaterThanOrEqual(groups, 3, "Die beiden Serien und die Kopie fehlen: \(state.label)")

        // Vergleichen: blättern, anders entscheiden, zurück zum Vorschlag
        app.buttons["gruppe-0-vergleichen"].firstMatch.tap()
        let info = app.staticTexts["vergleich-info"].firstMatch
        XCTAssertTrue(info.waitForExistence(timeout: 20), "Der Vergleich öffnet sich nicht")
        pause(1.5)
        snap("d-3-vergleich")
        XCTAssertTrue(info.label.hasPrefix("Vorschlag"), "Zuerst muss das beste Foto erscheinen: \(info.label)")
        app.cells["vergleich-klein-1"].firstMatch.tap()
        pause(1.2)
        app.buttons["vergleich-bleibt"].firstMatch.tap()
        pause(0.8)
        XCTAssertEqual(app.cells["vergleich-klein-1"].firstMatch.value as? String, "bleibt")
        app.buttons["vergleich-weg"].firstMatch.tap()
        pause(0.8)
        XCTAssertEqual(app.cells["vergleich-klein-1"].firstMatch.value as? String, "wird gelöscht")
        snap("d-4-vergleich-weg")
        app.buttons["vergleich-zurueck"].firstMatch.tap()
        pause(1.5)

        // Nur diese eine Gruppe löschen
        let single = app.buttons["gruppe-0-loeschen"].firstMatch
        XCTAssertTrue(single.waitForExistence(timeout: 20))
        let few = number(in: single.label.components(separatedBy: " ").first)
        XCTAssertGreaterThan(few, 0, "Der Knopf nennt keine Zahl: \(single.label)")
        single.tap()
        confirmDeletion(snapshot: "d-5-nachfrage")
        pause(0.9)
        snap("d-6-zerfaellt")
        pause(2.5)
        snap("d-7-danach")
        XCTAssertEqual(total(), before - few, "Es darf nur diese eine Gruppe aufgeräumt sein")
        XCTAssertEqual(number(in: state.label.components(separatedBy: ", ").first), groups - 1)

        // Den Rest auf einmal
        let all = app.buttons["alle-doppelten"].firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 20))
        let rest = number(in: all.label.components(separatedBy: " Foto").first)
        all.tap()
        confirmDeletion(snapshot: "d-8-nachfrage-alle")
        let next = app.buttons["weiter"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 40), "Das Finale erscheint nicht")
        pause(4)
        snap("d-9-finale")
        next.tap()
        XCTAssertTrue(state.waitForExistence(timeout: 30))
        pause(2)
        snap("d-10-alles-einmalig")
        XCTAssertEqual(total(), before - few - rest)
        XCTAssertGreaterThanOrEqual(few + rest, 9, "Fünf aus der ersten Serie, drei aus der zweiten und eine Kopie sind zu viel")
        XCTAssertTrue(state.label.contains("Keine doppelten"), state.label)

        // Zurück zum Wischen
        home.tap()
        XCTAssertTrue(app.buttons["jahr-2024"].firstMatch.waitForExistence(timeout: 20), "Vom Pool muss ein Foto übrig bleiben")
        pause(1.5)
        snap("d-11-wieder-wischen")
    }

    /// Ohne Erlaubnis erklärt die App, wo man sie nachholt.
    func testZugriffAbgelehnt() {
        app.resetAuthorizationStatus(for: .photos)
        app.launch()
        let button = app.buttons["los"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60))
        pause(3)
        button.tap()
        answerPrompt(["don", "nicht"])
        let hint = app.staticTexts["Ohne Fotos kein Platz."].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 30), "Der Hinweis auf die Einstellungen fehlt")
        pause(4)
        snap("0-abgelehnt")
    }
}
