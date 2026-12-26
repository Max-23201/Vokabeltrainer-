import XCTest

/// Einmal durch die ganze App, mit echten Fotos in der Mediathek des Simulators: ansehen, wischen, zurücknehmen, prüfen, löschen.
final class AblaufTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demoGezeigt", "YES", "-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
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

    /// Startet die App bis zur Übersicht. Beim ersten Mal wird der Zugriff auf die Fotos erlaubt.
    private func enter() {
        app.launch()
        let mark = app.otherElements["marke"].firstMatch, start = app.buttons["los"].firstMatch
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if mark.exists { return }
            if start.exists {
                pause(3)
                start.tap()
                answerPrompt(allow, retry: start)
                XCTAssertTrue(mark.waitForExistence(timeout: 60), "Nach der Erlaubnis erscheint die Übersicht nicht")
                return
            }
            pause(0.5)
        }
        XCTFail("Die Übersicht erscheint nicht")
    }

    /// Anzahl aus der Beschriftung „Lichtung, 60 Fotos, 188 MB“
    private func total() -> Int {
        let label = app.otherElements["marke"].firstMatch.label
        let digits = label.components(separatedBy: ", ").dropFirst().first?.filter(\.isNumber) ?? ""
        return Int(digits) ?? -1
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

    private func confirmDeletion() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let names = ["Löschen", "Delete"]
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline {
            for host in [springboard, app!] {
                for name in names {
                    let button = host.alerts.buttons[name].firstMatch
                    if button.exists {
                        pause(1)
                        snap("7-nachfrage")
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
        let mark = app.otherElements["marke"].firstMatch
        pause(6)
        snap("1-uebersicht")
        XCTAssertGreaterThan(colorShare(in: CGRect(x: 0, y: 0.6, width: 1, height: 0.38)), 0.1, "Die Monate haben keine Farben")
        let before = total()
        XCTAssertGreaterThan(before, 5, "Es sind keine Fotos in der Mediathek")

        // Scrollen und zurück
        app.swipeUp()
        pause(1)
        snap("2-gescrollt")
        app.swipeDown()
        app.swipeDown()
        pause(1.5)

        // Stapel „Neu“ öffnen
        app.buttons["neu"].firstMatch.tap()
        let photo = app.images["foto"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "Die Bühne öffnet sich nicht")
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
        XCTAssertTrue(mark.waitForExistence(timeout: 30))
        pause(2.5)
        snap("9-danach")
        XCTAssertEqual(total(), before - 3, "Es müssen genau die drei bestätigten Fotos fehlen")
    }

    func testVorgemerktesUeberlebtNeustart() {
        enter()
        pause(2)
        app.buttons["zufall"].firstMatch.tap()
        XCTAssertTrue(app.images["foto"].firstMatch.waitForExistence(timeout: 30))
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
        let videos = app.buttons["videos"].firstMatch
        XCTAssertTrue(videos.waitForExistence(timeout: 30), "Der Stapel mit Videos fehlt")
        videos.tap()
        XCTAssertTrue(app.images["foto"].firstMatch.waitForExistence(timeout: 30))
        pause(3)
        snap("v-video")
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
        app.buttons["gross"].firstMatch.tap()
        XCTAssertTrue(app.images["foto"].firstMatch.waitForExistence(timeout: 30), "Die Bühne öffnet sich nicht")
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
        XCTAssertEqual(app.state, .runningForeground, "Die App ist abgestürzt")
    }

    /// Der erste Start: Die App stellt sich vor, fragt nach den Fotos und zeigt sie dann.
    func testWillkommen() {
        app.resetAuthorizationStatus(for: .photos)
        app.launch()
        let button = app.buttons["los"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 60), "Der Willkommensbildschirm fehlt")
        pause(4)
        snap("0-willkommen")
        button.tap()
        answerPrompt(allow, snapshot: "0-zugriff")
        XCTAssertTrue(app.otherElements["marke"].firstMatch.waitForExistence(timeout: 60), "Nach der Erlaubnis erscheint die Übersicht nicht")
        XCTAssertGreaterThan(total(), 5)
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
