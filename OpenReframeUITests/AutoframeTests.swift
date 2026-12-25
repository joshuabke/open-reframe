// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Autoframe for all Shots and for one, with everything that can come in between. Vision really looks at the pictures.
final class AutoframeTests: AppCase {
    private var picture: XCUIElement { app.descendants(matching: .any)["picture"].firstMatch }
    private var progress: XCUIElement { app.descendants(matching: .any)["autoframe-progress"].firstMatch }
    private var card: XCUIElement { app.buttons["Autoframe, Setzt ihn für dich auf die Personen"] }
    private var mode: XCUIElement { app.buttons["Autoframe"] }

    /// A face, two people who do not fit together, nothing, three people, the first face again, and another face.
    private static let video = TestVideo(scenes: [50, 50, 50, 50, 50, 50], pictures: [
        0: .film("schnitt-a"), 1: .film("k01"), 2: .shapes, 3: .film("k09"), 4: .film("schnitt-a"), 5: .film("schnitt-b"),
    ])

    private struct Framed: Equatable {
        var mode: String
        var cx: Double
        var isChangedByHand: Bool
    }

    /// Of every Shot, as it is on the disk.
    private var framed: [Framed] {
        get throws {
            try shots.map { shot in
                let mode = try XCTUnwrap(shot["mode"] as? String)
                let framing = try XCTUnwrap((shot["framings"] as? [String: Any])?[mode] as? [String: Any])
                let start = try XCTUnwrap((framing["path"] as? [String: Any])?["start"] as? [String: Any])
                return Framed(mode: mode, cx: try XCTUnwrap(start["cx"] as? Double), isChangedByHand: shot["changedByHand"] as? Bool ?? false)
            }
        }
    }

    private func saved(_ what: String, timeout: TimeInterval = 10, line: UInt = #line, _ isRight: ([Framed]) -> Bool) {
        wait(what, timeout: timeout, line: line) { (try? framed).map(isRight) ?? false }
    }

    private func drag(_ x: CGFloat) {
        let start = picture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: x, dy: 0)), withVelocity: .default, thenHoldForDuration: 0.1)
    }

    private func open(holdAutoframe: Int? = nil, look: Look = .dark) async throws {
        let file = try await video(Self.video, named: "Grachtenfilm_final.mov")
        launch(file: file, holdAutoframe: holdAutoframe, look: look)
        tap("Aus Dateien wählen")
        XCTAssert(app.buttons["Shot 6"].waitForExistence(timeout: 120))
    }

    private func words(_ start: String, timeout: TimeInterval = 10, line: UInt = #line) {
        let words = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
        wait("“\(start)”", timeout: timeout, line: line) { words.exists }
    }

    func testAllShots() async throws {
        try await open(holdAutoframe: 2)
        tap("Shot 4")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-60)
        saved("the drag") { $0[3].isChangedByHand && $0[3].cx > 0.52 }
        tap("Alle Shots")
        let before = try framed

        // Two taps are one run, and cancelling it changes nothing.
        XCTAssert(card.waitForExistence(timeout: 10))
        let place = card.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        place.tap()
        place.tap()
        wait("the third Shot", timeout: 60) { progress.label == "Autoframe: Shot 3 von 5" }
        XCTAssertFalse(card.isEnabled)
        sleep(1)
        picture("uebersicht-autoframe-laeuft-dark")
        tap("Autoframe abbrechen")
        XCTAssert(progress.waitForNonExistence(timeout: 5))
        XCTAssertEqual(try framed, before)

        // While it runs, the video plays, and what the user changes stays.
        card.tap()
        wait("the third Shot again", timeout: 60) { progress.label == "Autoframe: Shot 3 von 5" }
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        tap("Abspielen")
        XCTAssert(app.buttons["Pause"].waitForExistence(timeout: 10))
        tap("Pause")
        tap("Shot 1")
        drag(40)
        saved("a drag meanwhile") { $0[0].isChangedByHand }
        tap("Rückgängig")
        saved("undo meanwhile") { $0[0] == before[0] }
        tap("Wiederholen")
        saved("redo meanwhile") { $0[0].isChangedByHand }
        XCTAssert(progress.exists)
        picture("editor-autoframe-laeuft-dark")
        mode.tap()
        text("Autoframe läuft noch.")
        let mine = try framed
        try Data().write(to: goOn)
        saved("the result", timeout: 60) { $0.map(\.mode) == ["manual", "autoframe", "manual", "manual", "autoframe", "autoframe"] }
        let result = try framed
        XCTAssertEqual([result[0], result[2], result[3]], [mine[0], mine[2], mine[3]])
        XCTAssert((0.48 ... 0.62).contains(result[4].cx), "\(result[4].cx)")

        // The overview says what came of it.
        tap("Alle Shots")
        words("Autoframe hat den Ausschnitt in 3 von 6 Shots gesetzt. Bei ? war es unsicher. In 1 Shot war kein Motiv zu finden")
        let marked = app.buttons["Shot 2"]
        XCTAssertEqual(marked.value as? String, "2,0 Sekunden, Autoframe war hier unsicher")
        tap("Den unsicheren ansehen")
        XCTAssert(app.buttons["Shot 1"].waitForNonExistence(timeout: 5))
        XCTAssert(marked.exists && !app.buttons["Shot 6"].exists)
        sleep(1)
        picture("uebersicht-nur-unsichere")

        // As soon as the user moves it, it is his.
        marked.tap()
        words("Autoframe war hier unsicher: Zwei Personen, nur eine passt ins Bild")
        XCTAssert(mode.isSelected)
        drag(-30)
        saved("the drag of the unsure one") { $0[1].mode == "manual" && $0[1].isChangedByHand }
        XCTAssert(app.buttons["Manuell"].isSelected)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'unsicher'")).firstMatch.exists)
        tap("Alle Shots")
        XCTAssert(app.buttons["Shot 6"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Den unsicheren ansehen"].exists)

        // The run is one step.
        tap("Rückgängig")
        saved("undo of the drag") { $0 == result }
        tap("Rückgängig")
        saved("undo of the run") { $0 == mine }
        text("Tippe auf einen Shot, wenn der Ausschnitt dort woanders hin soll.")

        // "Alle" in the editor is the same.
        tap("Shot 6")
        tap("Alle Shots zusammen")
        XCTAssert(app.buttons["Manuell"].isSelected)
        mode.tap()
        saved("the same result", timeout: 60) { $0 == result }
        words("Autoframe hat 3 Shots gesetzt, bei 1 war es unsicher.")
        XCTAssert(mode.isSelected)
        picture("alle-autoframe")
        tap("Manuell")
        saved("all by hand again") { $0 == mine }
    }

    func testOneShot() async throws {
        try await open()
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        XCTAssert(app.buttons["Manuell"].isSelected)
        mode.tap()
        saved("the suggestion", timeout: 60) { $0[0].mode == "autoframe" && !$0[0].isChangedByHand && $0.dropFirst().allSatisfy { $0.mode == "manual" } }
        let suggested = try framed[0].cx
        XCTAssert((0.48 ... 0.62).contains(suggested), "\(suggested)")

        // Each Mode keeps its Crop, and fingers go on in Manual.
        tap("Manuell")
        saved("the centre") { $0[0].mode == "manual" && $0[0].cx == 0.5 }
        mode.tap()
        saved("the suggestion again") { $0[0].mode == "autoframe" && $0[0].cx == suggested }
        drag(-80)
        saved("a drag") { $0[0].mode == "manual" && $0[0].cx > suggested + 0.03 }
        XCTAssert(app.buttons["Manuell"].isSelected)

        // Nothing there: nothing happens, and the app says so.
        tap("Shot 3")
        let before = try framed
        mode.tap()
        text("In Shot 3 hat Autoframe kein Motiv gefunden. Er bleibt, wie er ist.", timeout: 60)
        picture("kein-motiv")
        XCTAssertEqual(try framed, before)

        // On request also for a Shot that was changed by hand.
        tap("Shot 1")
        tap("Mehr")
        tap("Neuer Vorschlag, Autoframe nur für diesen Shot")
        saved("a new suggestion", timeout: 60) { $0[0].mode == "autoframe" && $0[0].cx == suggested }
        tap("Mehr")
        tap("Neuer Vorschlag, Autoframe nur für diesen Shot")
        text("Autoframe schlägt wieder denselben Ausschnitt vor.", timeout: 60)
    }

    func testSimilarShots() async throws {
        try await open()
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-60)
        saved("the drag") { $0[0].isChangedByHand }
        let cx = try framed[0].cx
        let similar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Auf ähnliche Shots anwenden'")).firstMatch
        let found = "Auf ähnliche Shots anwenden, 1 gefunden. Welche es sein sollen, wählst du im nächsten Schritt."
        tap("Mehr")
        wait("the similar Shots", timeout: 60) { similar.label == found }
        similar.tap()
        text("Diese Shots sehen aus wie Shot 1. Tippe an, welche denselben Ausschnitt bekommen.")
        // Behind the sheet are the Shots of the strip.
        let tile = app.buttons.matching(NSPredicate(format: "label == 'Shot 5' AND value == '2,0\u{a0}s'")).firstMatch
        XCTAssert(tile.waitForExistence(timeout: 10) && tile.isSelected)
        sleep(1)
        picture("blatt-aehnliche-dark")
        tile.tap()
        XCTAssertFalse(tile.isSelected)
        XCTAssertFalse(app.buttons["Auf 0 Shots anwenden"].isEnabled)
        tile.tap()
        tap("Auf 1 Shot anwenden")
        text("Auf 1 Shot angewendet.")
        saved("the same Crop") { $0[4] == Framed(mode: "manual", cx: cx, isChangedByHand: true) && $0[3].cx == 0.5 }
        tap("Rückgängig")
        saved("undo") { $0[4].cx == 0.5 && !$0[4].isChangedByHand && $0[0].cx == cx }

        // One that was changed by hand is there, but the user has to pick it.
        tap("Shot 5")
        drag(60)
        saved("the drag of the other") { $0[4].isChangedByHand }
        tap("Shot 1")
        tap("Mehr")
        wait("the similar Shots again", timeout: 60) { similar.label == found }
        similar.tap()
        let own = app.buttons.matching(NSPredicate(format: "label == 'Shot 5' AND value == 'von Hand gesetzt'")).firstMatch
        XCTAssert(own.waitForExistence(timeout: 10) && !own.isSelected)
        sleep(1)
        picture("blatt-aehnliche-von-hand")
        tap("Abbrechen")

        // Nobody looks like this one.
        tap("Shot 6")
        tap("Mehr")
        wait("no similar Shot", timeout: 60) { similar.label == "Auf ähnliche Shots anwenden, Kein anderer Shot sieht so aus" && !similar.isEnabled }
    }

    /// The app, the export and the Library end a run. Nothing has changed then, and it can be started again.
    func testLeaving() async throws {
        try await open(holdAutoframe: 1)
        let before = try framed
        card.tap()
        wait("the second Shot", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        text("Autoframe wurde unterbrochen und hat nichts geändert.")
        XCTAssertFalse(progress.exists)
        XCTAssertEqual(try framed, before)
        picture("autoframe-unterbrochen")

        card.tap()
        wait("the second Shot again", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        tap("Export")
        XCTAssert(app.buttons["Exportieren"].waitForExistence(timeout: 10))
        tap("Zurück")
        text("Autoframe wurde unterbrochen und hat nichts geändert.")
        XCTAssertEqual(try framed, before)

        card.tap()
        wait("the second Shot once more", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        tap("Zurück")
        text("Deine Videos")
        try Data().write(to: goOn)
        app.cells.buttons.firstMatch.tap()
        XCTAssert(card.waitForExistence(timeout: 20))
        sleep(3)
        XCTAssertEqual(try framed, before)
        // To the end, and then a run is broken off by deleting the Project.
        card.tap()
        saved("the result", timeout: 60) { $0.map(\.mode) == ["autoframe", "autoframe", "manual", "autoframe", "autoframe", "autoframe"] }
        text("Deine Videos", after: "Zurück")
        app.cells.buttons.firstMatch.tap()
        XCTAssert(card.waitForExistence(timeout: 20))
        words("Autoframe hat den Ausschnitt in 5 von 6 Shots gesetzt.")
        card.tap()
        text("Deine Videos", after: "Zurück")
        app.cells.buttons.firstMatch.swipeLeft()
        tap("Löschen")
        wait("deleting") { folders.isEmpty }
        text("Dein Video in einem anderen Format")
    }

    private func text(_ text: String, after button: String) {
        tap(button)
        self.text(text)
    }

    // MARK: Every screen, for a look next to the mockups

    func testScreens() async throws {
        let file = try await video(Self.video, named: "Grachtenfilm_final.mov")
        launch(file: file)
        tap("Aus Dateien wählen")
        XCTAssert(app.buttons["Shot 6"].waitForExistence(timeout: 120))
        card.tap()
        saved("the result", timeout: 60) { $0[5].mode == "autoframe" }
        for look in Look.allCases {
            launch(file: file, holdAutoframe: 2, look: look)
            text("Deine Videos")
            app.cells.buttons.firstMatch.tap()
            let shot = app.buttons["Shot 2"]
            XCTAssert(shot.waitForExistence(timeout: 20))
            sleep(2)
            picture("uebersicht-autoframe-\(look)")
            shot.tap()
            words("Autoframe war hier unsicher")
            sleep(1)
            picture("hinweis-unsicher-\(look)")
            tap("Mehr")
            let similar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Auf ähnliche Shots anwenden'")).firstMatch
            XCTAssert(similar.waitForExistence(timeout: 10))
            wait("no similar Shot", timeout: 60) { !similar.isEnabled }
            picture("blatt-mehr-autoframe-\(look)")
            app.swipeDown(velocity: .fast)
            tap("Shot 1")
            tap("Mehr")
            wait("a similar Shot", timeout: 60) { similar.label.contains("1 gefunden") }
            similar.tap()
            words("Diese Shots sehen aus wie Shot 1")
            sleep(1)
            picture("blatt-aehnliche-\(look)")
            app.buttons["Abbrechen"].firstMatch.tap()
            tap("Alle Shots zusammen")
            mode.tap()
            wait("the third Shot", timeout: 60) { progress.label == "Autoframe: Shot 3 von 6" }
            sleep(1)
            picture("alle-autoframe-laeuft-\(look)")
            tap("Alle Shots")
            sleep(1)
            if look == .large { app.swipeUp() }
            picture("uebersicht-laeuft-\(look)")
        }
    }

    func testAccessibility() async throws {
        try await open(holdAutoframe: 2)
        let audit = {
            try self.app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
                // Because its text changes often, the audit takes it for something to tap.
                issue.auditType == .hitRegion && issue.element?.label.hasPrefix("Autoframe: Shot") == true
            }
        }
        card.tap()
        wait("the third Shot", timeout: 60) { progress.label == "Autoframe: Shot 3 von 6" }
        try audit()
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 10))
        try audit()
        try Data().write(to: goOn)
        saved("the result", timeout: 60) { $0[1].mode == "autoframe" }
        try audit()
        tap("Shot 1")
        tap("Mehr")
        let similar = app.buttons.matching(NSPredicate(format: "label CONTAINS '1 gefunden'")).firstMatch
        XCTAssert(similar.waitForExistence(timeout: 60))
        try audit()
        similar.tap()
        words("Diese Shots sehen aus wie Shot 1")
        try audit()
        tap("Abbrechen")
        tap("Alle Shots")
        XCTAssert(app.buttons["Die 2 unsicheren ansehen"].waitForExistence(timeout: 10))
        try audit()
    }
}
