// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// Autoframe for all Shots and for one, with everything that can come in between. Vision really looks at the pictures.
final class AutoframeTests: EditorCase {
    private var progress: XCUIElement { app.descendants(matching: .any)["autoframe-progress"].firstMatch }
    private var card: XCUIElement { app.buttons["Autoframe, Setzt ihn für dich in allen Shots"] }
    private var mode: XCUIElement { app.buttons["Autoframe"] }
    private var attention: XCUIElement { app.buttons["attention"].firstMatch }
    private static let (looksAtMovement, looksAtPeople) = ("Autoframe achtet auf Bewegung. Auf Personen umschalten", "Autoframe achtet zuerst auf Personen. Auf Bewegung umschalten")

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

    private func kept(_ what: String, timeout: TimeInterval = 10, line: UInt = #line, _ isRight: ([Framed]) -> Bool) {
        wait(what, timeout: timeout, line: line) { (try? framed).map(isRight) ?? false }
    }

    private func open(holdAutoframe: Int? = nil, look: Look = .dark) throws {
        let file = try video(Self.video, named: "Grachtenfilm_final.mov")
        launch(file: file, holdAutoframe: holdAutoframe, look: look)
        importVideo()
        overview(6)
        lookAtPeopleFirst()
    }

    /// For all Shots, in the overview. The pictures of most tests stand still, only people are a Subject in them.
    private func lookAtPeopleFirst(line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(attention.waitForExistence(timeout: 20), line: line)
        XCTAssertEqual(attention.label, Self.looksAtMovement, line: line)
        attention.tap()
        text("Autoframe achtet jetzt zuerst auf Personen.", line: line)
        XCTAssertEqual(attention.label, Self.looksAtPeople, line: line)
    }

    /// Stays in the editor, where the import leads to, with the search at a stop in the second piece.
    private func openDuringTheSearch(_ video: TestVideo) throws {
        launch(file: try self.video(video, named: "Grachtenfilm_final.mov"), hold: 400, holdAutoframe: 1)
        importVideo()
        editorOpensByItself()
    }

    private func letAutoframeGoOn() throws { try Data().write(to: autoframeGoOn) }

    func testAllShots() throws {
        try open(holdAutoframe: 2)
        tap("Shot 4")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-60)
        kept("the drag") { $0[3].isChangedByHand && $0[3].cx > 0.52 }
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
        kept("a drag meanwhile") { $0[0].isChangedByHand }
        tap("Rückgängig")
        kept("undo meanwhile") { $0[0] == before[0] }
        tap("Wiederholen")
        kept("redo meanwhile") { $0[0].isChangedByHand }
        XCTAssert(progress.exists)
        picture("editor-autoframe-laeuft-dark")
        mode.tap()
        text("Autoframe läuft noch.")
        let mine = try framed
        try letAutoframeGoOn()
        kept("the result", timeout: 60) { $0.map(\.mode) == ["manual", "autoframe", "manual", "manual", "autoframe", "autoframe"] }
        let result = try framed
        XCTAssertEqual([result[0], result[2], result[3]], [mine[0], mine[2], mine[3]])
        XCTAssert((0.48 ... 0.62).contains(result[4].cx), "\(result[4].cx)")

        // The overview says what came of it.
        tap("Alle Shots")
        words("Autoframe hat den Ausschnitt in 3 von 6 Shots gesetzt. Bei 1 Shot war es unsicher. In 1 Shot war kein Motiv zu finden")
        let marked = app.buttons["Shot 2"]
        XCTAssertEqual(marked.value as? String, "2,0 Sekunden, Autoframe war hier unsicher")
        tap("Den unsicheren ansehen")
        XCTAssert(app.buttons["Shot 1"].waitForNonExistence(timeout: 5))
        XCTAssert(marked.exists && !app.buttons["Shot 6"].exists)
        sleep(1)
        picture("uebersicht-nur-unsichere")

        // As soon as the user moves it, it is his.
        marked.tap()
        words("Autoframe war hier unsicher: Zwei Motive, nur eins passt ins Bild")
        XCTAssert(mode.isSelected)
        drag(-30)
        kept("the drag of the unsure one") { $0[1].mode == "manual" && $0[1].isChangedByHand }
        XCTAssert(app.buttons["Manuell"].isSelected)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'unsicher'")).firstMatch.exists)
        tap("Alle Shots")
        XCTAssert(app.buttons["Shot 6"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Den unsicheren ansehen"].exists)

        // The run is one step.
        tap("Rückgängig")
        kept("undo of the drag") { $0 == result }
        tap("Rückgängig")
        kept("undo of the run") { $0 == mine }
        text("Tippe auf einen Shot, wenn der Ausschnitt dort woanders hin soll.")

        // A run may end while all Shots are moved. The first words of the overview are not there to say it.
        try FileManager.default.removeItem(at: autoframeGoOn)
        card.tap()
        wait("the third Shot once more", timeout: 60) { progress.label == "Autoframe: Shot 3 von 4" }
        startMoving()
        XCTAssert(progress.exists && app.buttons["Autoframe abbrechen"].isHittable)
        picture("verschieben-autoframe-laeuft")
        try letAutoframeGoOn()
        kept("the same result", timeout: 60) { $0 == result }
        text("Autoframe hat 3 Shots gesetzt, bei 1 war es unsicher. In 1 Shot war kein Motiv zu finden, er bleibt, wie er ist.")
        picture("alle-autoframe")
        tap("Rückgängig")
        kept("all by hand again") { $0 == mine }
    }

    /// After it the Shots are as they were when the run began. It must not set them all the same, be it all of them or one.
    func testBackToTheCentreEndsTheRun() throws {
        try open(holdAutoframe: 1)
        let before = try framed
        card.tap()
        wait("the second Shot", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        startMoving()
        push(tile(1), -30)
        kept("the drag of all") { $0.allSatisfy { $0.cx > 0.52 } }
        XCTAssert(progress.exists)
        tap("Ausschnitte zurücksetzen")
        kept("all in the centre") { $0 == before }
        XCTAssert(progress.waitForNonExistence(timeout: 5))
        try letAutoframeGoOn()
        sleep(3)
        XCTAssertEqual(try framed, before)

        // One alone: the run goes on without it.
        try FileManager.default.removeItem(at: autoframeGoOn)
        tap("Fertig")
        card.tap()
        wait("the second Shot again", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        startMoving()
        tap("Einzeln")
        XCTAssert(oneMoving.waitForExistence(timeout: 10))
        push(oneMoving, 40)
        kept("the drag of one") { $0[0].isChangedByHand }
        tap("Ausschnitt zurücksetzen")
        kept("the one in the centre") { $0 == before }
        try letAutoframeGoOn()
        kept("the others", timeout: 60) { $0.map(\.mode) == ["manual", "autoframe", "manual", "autoframe", "autoframe", "autoframe"] }
    }

    func testOneShot() throws {
        try open()
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        XCTAssert(app.buttons["Manuell"].isSelected)
        mode.tap()
        kept("the suggestion", timeout: 60) { $0[0].mode == "autoframe" && !$0[0].isChangedByHand && $0.dropFirst().allSatisfy { $0.mode == "manual" } }
        let suggested = try framed[0].cx
        XCTAssert((0.48 ... 0.62).contains(suggested), "\(suggested)")

        // Each Mode keeps its Crop, and fingers go on in Manual.
        tap("Manuell")
        kept("the centre") { $0[0].mode == "manual" && $0[0].cx == 0.5 }
        mode.tap()
        kept("the suggestion again") { $0[0].mode == "autoframe" && $0[0].cx == suggested }
        drag(-80)
        kept("a drag") { $0[0].mode == "manual" && $0[0].cx > suggested + 0.03 }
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
        kept("a new suggestion", timeout: 60) { $0[0].mode == "autoframe" && $0[0].cx == suggested }
        tap("Mehr")
        tap("Neuer Vorschlag, Autoframe nur für diesen Shot")
        text("Autoframe schlägt wieder denselben Ausschnitt vor.", timeout: 60)
    }

    /// Movement if nobody says otherwise. One Shot is switched in the editor and searched at once, all of them only for the
    /// next run.
    func testWhatItLooksAt() throws {
        launch(file: try video(TestVideo(scenes: [50, 250], pictures: [0: .filmAndDisc("schnitt-a"), 1: .film("schnitt-b")]), named: "Grachtenfilm_final.mov"), holdAutoframe: 1)
        try letAutoframeGoOn()
        importVideo()
        overview(2)
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        XCTAssertFalse(attention.exists)
        mode.tap()
        kept("the disc and not the face", timeout: 60) { $0[0].mode == "autoframe" && $0[0].cx < 0.3 }
        let moving = try framed
        wait("the button", timeout: 10) { attention.exists && attention.label == Self.looksAtMovement }
        picture("autoframe-bewegung")

        // While it searches the button already shows what for, and a second tap takes it back.
        try FileManager.default.removeItem(at: autoframeGoOn)
        attention.tap()
        words("Sucht nach Personen")
        XCTAssertEqual(attention.label, Self.looksAtPeople)
        picture("autoframe-sucht")
        attention.tap()
        XCTAssert(progress.waitForNonExistence(timeout: 5))
        XCTAssertEqual(attention.label, Self.looksAtMovement)
        XCTAssertEqual(try framed, moving)

        // Back in the centre nobody needs it any more, and the button goes with the Mode.
        attention.tap()
        words("Sucht nach Personen")
        tap("Ausschnitt zurücksetzen")
        kept("the centre") { $0[0].mode == "manual" && $0[0].cx == 0.5 }
        XCTAssert(progress.waitForNonExistence(timeout: 5) && attention.waitForNonExistence(timeout: 5))
        tap("Rückgängig")
        kept("the disc after undo") { $0 == moving }
        XCTAssertEqual(attention.label, Self.looksAtMovement)

        // While the video runs on into a Shot in another Mode, the button stays and is dimmed.
        tap("Abspielen")
        wait("the next Shot", timeout: 20) { app.buttons["Shot 2"].isSelected }
        XCTAssert(attention.exists && !attention.isEnabled)
        tap("Pause")
        XCTAssert(attention.waitForNonExistence(timeout: 5))
        tap("Shot 1")
        XCTAssert(attention.waitForExistence(timeout: 5) && attention.isEnabled)

        try letAutoframeGoOn()
        attention.tap()
        text("Autoframe achtet jetzt zuerst auf Personen.", timeout: 60)
        kept("the face") { (0.48 ... 0.62).contains($0[0].cx) && $0[1] == moving[1] }
        XCTAssertEqual(attention.label, Self.looksAtPeople)
        picture("autoframe-personen")
        // One step, with the choice.
        tap("Rückgängig")
        kept("the disc again") { $0 == moving }
        wait("the choice from before", timeout: 5) { attention.label == Self.looksAtMovement }

        // Nothing moves. In this Mode there is no button, so the message has one.
        tap("Shot 2")
        mode.tap()
        text("In Shot 2 bewegt sich nichts. Er bleibt, wie er ist.", timeout: 60)
        XCTAssertFalse(attention.exists)
        XCTAssertEqual(try framed, moving)
        picture("autoframe-nichts")
        tap("Personen zuerst versuchen")
        kept("the face in the second Shot", timeout: 60) { $0[1].mode == "autoframe" && $0[1].isChangedByHand && $0[0] == moving[0] }
        wait("the choice of this Shot", timeout: 5) { attention.exists && attention.label == Self.looksAtPeople }
        let both = try framed

        // For all of them it only switches, and stays when the app is closed.
        tap("Alle Shots")
        lookAtPeopleFirst()
        picture("uebersicht-autoframe-wahl")
        XCTAssertFalse(progress.exists)
        XCTAssertEqual(try framed, both)
        app.terminate()
        app.launch()
        openFirstProject()
        XCTAssert(attention.waitForExistence(timeout: 20))
        XCTAssertEqual(attention.label, Self.looksAtPeople)
        card.tap()
        kept("the faces", timeout: 60) { (0.48 ... 0.62).contains($0[0].cx) && $0[1] == both[1] }
    }

    func testSimilarShots() throws {
        try open()
        tap("Shot 1")
        XCTAssert(picture.waitForExistence(timeout: 20))
        drag(-60)
        kept("the drag") { $0[0].isChangedByHand }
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
        kept("the same Crop") { $0[4] == Framed(mode: "manual", cx: cx, isChangedByHand: true) && $0[3].cx == 0.5 }
        tap("Rückgängig")
        kept("undo") { $0[4].cx == 0.5 && !$0[4].isChangedByHand && $0[0].cx == cx }

        // One that was changed by hand is there, but the user has to pick it.
        tap("Shot 5")
        drag(60)
        kept("the drag of the other") { $0[4].isChangedByHand }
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

    /// The Shot at the end is found while "Mehr" is open.
    func testMoreSimilarShotsAreFoundMeanwhile() throws {
        try openDuringTheSearch(TestVideo(scenes: [120, 100, 140, 90, 110, 60], pictures: [
            0: .film("schnitt-a"), 1: .shapes, 2: .film("k01"), 3: .shapes, 4: .film("schnitt-b"), 5: .film("schnitt-a"),
        ]))
        words("von bisher 3")
        // Where the editor begins.
        XCTAssert(app.buttons["Shot 1"].isSelected)
        tap("Mehr")
        let similar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Auf ähnliche Shots anwenden'")).firstMatch
        wait("no similar Shot yet", timeout: 60) { similar.label == "Auf ähnliche Shots anwenden, Kein anderer Shot sieht so aus" }
        try Data().write(to: goOn)
        wait("a similar Shot", timeout: 90) { similar.label.contains("1 gefunden") && similar.isEnabled }
    }

    /// A Cut just before the end of a piece is found with the next one. It lies in front of the picture, so the editor goes
    /// on to the Shot behind it. The open sheet stays with its own.
    func testACutIsFoundWhileSimilarShotsArePicked() throws {
        try openDuringTheSearch(TestVideo(scenes: [100, 20, 177, 200, 123], pictures: [
            0: .film("schnitt-a"), 1: .shapes, 2: .film("schnitt-a"), 3: .film("k01"), 4: .shapes,
        ]))
        words("von bisher 3")
        tap("Shot 3")
        drag(-60)
        kept("the drag") { $0[2].isChangedByHand }
        let cx = try framed[2].cx
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        tap("Mehr")
        let similar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Auf ähnliche Shots anwenden'")).firstMatch
        wait("the similar Shot", timeout: 60) { similar.label.contains("1 gefunden") }
        similar.tap()
        let title = "Diese Shots sehen aus wie Shot 3. Tippe an, welche denselben Ausschnitt bekommen."
        text(title)
        try Data().write(to: goOn)
        wait("the Cut") { (try? starts) == [0, 100, 120, 297, 497] }
        sleep(1)
        XCTAssert(app.staticTexts[title].exists)
        tap("Auf 1 Shot anwenden")
        kept("the same Crop") { $0[0] == Framed(mode: "manual", cx: cx, isChangedByHand: true) && $0[3].cx == 0.5 }
    }

    /// All Shots wait for the last Cut, and one Shot for its end.
    func testWhileCutsAreSearched() throws {
        try openDuringTheSearch(TestVideo(scenes: [120, 100, 140, 90, 110, 60], pictures: [
            0: .film("schnitt-a"), 1: .shapes, 2: .film("k01"), 3: .shapes, 4: .film("schnitt-b"), 5: .film("schnitt-a"),
        ]))
        words("von bisher 3")
        tap("Alle Shots")
        lookAtPeopleFirst()
        tap("Shot 3")
        tap("Autoframe")
        words("Autoframe geht hier, sobald das Ende dieses Shots gefunden ist.")
        picture("autoframe-letzter-shot-wartet")
        tap("Mehr")
        XCTAssert(app.buttons["Neuer Vorschlag, Wenn das Ende dieses Shots gefunden ist"].waitForExistence(timeout: 10))
        sleep(1)
        picture("blatt-mehr-wartet")
        closeSheet(with: app.buttons["Neuer Vorschlag, Wenn das Ende dieses Shots gefunden ist"])
        XCTAssertFalse(progress.exists)

        // This one has its end. What came of it is also seen in the overview.
        tap("Shot 2")
        tap("Autoframe")
        words("Autoframe sucht in Shot 2")
        tap("Alle Shots")
        let waiting = app.buttons["Autoframe, Wenn alle Schnitte gefunden sind"]
        XCTAssert(waiting.waitForExistence(timeout: 10))
        try audit()
        waiting.tap()
        words("Autoframe für alle geht, sobald alle Schnitte gefunden sind.")
        picture("uebersicht-autoframe-wartet")
        try letAutoframeGoOn()
        words("In Shot 2 hat Autoframe kein Motiv gefunden. Er bleibt, wie er ist.")
        picture("uebersicht-kein-motiv")
        tap("Shot 1")
        tap("Autoframe")
        kept("the suggestion", timeout: 60) { $0.map(\.mode) == ["autoframe", "manual", "manual"] }
        XCTAssertNotEqual(try project()["state"] as? String, "ready")

        // It goes as soon as the search is over, on the same screen.
        tap("Alle Shots")
        XCTAssert(waiting.waitForExistence(timeout: 10))
        try Data().write(to: goOn)
        XCTAssert(card.waitForExistence(timeout: 60))
        XCTAssertFalse(waiting.exists)
        card.tap()
        kept("the result", timeout: 60) { $0.map(\.mode) == ["autoframe", "manual", "autoframe", "manual", "autoframe", "autoframe"] }
    }

    /// A Cut just before the end of a piece is found with the next one. By then the user has split there and Autoframe has
    /// looked at pictures of both sides.
    func testACutIsFoundInTheShotMeanwhile() throws {
        try openDuringTheSearch(TestVideo(scenes: [297, 200, 123], pictures: [0: .film("schnitt-a"), 1: .film("k01"), 2: .shapes]))
        words("von bisher 1")
        position.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        tap("Shot teilen oder verbinden")
        tap("Hier teilen")
        wait("the split") { (try? starts) == [0, 299] }
        tap("Shot 1")
        tap("Autoframe")
        words("Autoframe sucht in Shot 1")
        try Data().write(to: goOn)
        wait("the Cut") { (try? starts) == [0, 297, 299, 497] }
        try letAutoframeGoOn()
        words("Der Shot hat jetzt andere Schnitte. Autoframe hat dort nichts geändert.")
        picture("autoframe-verworfen")
        XCTAssert(try framed.allSatisfy { $0 == Framed(mode: "manual", cx: 0.5, isChangedByHand: false) })
    }

    /// The app, the export and the Library end a run. Nothing has changed then, and it can be started again.
    func testLeaving() throws {
        try open(holdAutoframe: 1)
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
        app.cells.buttons.firstMatch.tap()

        // In the editor it is said once, and not every time the app comes back.
        XCTAssert(card.waitForExistence(timeout: 20))
        card.tap()
        tap("Shot 1")
        XCTAssert(mode.waitForExistence(timeout: 20))
        wait("the second Shot in the editor", timeout: 60) { progress.label == "Autoframe: Shot 2 von 6" }
        let interrupted = app.staticTexts["Autoframe wurde unterbrochen und hat nichts geändert."]
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssert(interrupted.waitForExistence(timeout: 10))
        XCTAssert(interrupted.waitForNonExistence(timeout: 15))
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()
        XCTAssertFalse(interrupted.waitForExistence(timeout: 3))
        tap("Alle Shots")
        tap("Zurück")
        text("Deine Videos")
        try letAutoframeGoOn()
        app.cells.buttons.firstMatch.tap()
        XCTAssert(card.waitForExistence(timeout: 20))
        sleep(3)
        XCTAssertEqual(try framed, before)
        // To the end, and then a run is broken off by deleting the Project.
        card.tap()
        kept("the result", timeout: 60) { $0.map(\.mode) == ["autoframe", "autoframe", "manual", "autoframe", "autoframe", "autoframe"] }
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

    func testScreens() throws {
        let file = try video(Self.video, named: "Grachtenfilm_final.mov")
        launch(file: file)
        importVideo()
        overview(6)
        lookAtPeopleFirst()
        card.tap()
        kept("the result", timeout: 60) { $0[5].mode == "autoframe" }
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
            closeSheet(with: similar)
            tap("Shot 1")
            tap("Mehr")
            wait("a similar Shot", timeout: 60) { similar.label.contains("1 gefunden") }
            similar.tap()
            words("Diese Shots sehen aus wie Shot 1")
            sleep(1)
            picture("blatt-aehnliche-\(look)")
            app.buttons["Abbrechen"].firstMatch.tap()
            tap("Alle Shots")
            if look == .large { app.swipeUp() }
            card.tap()
            wait("the third Shot", timeout: 60) { progress.label == "Autoframe: Shot 3 von 6" }
            if look == .large { app.swipeDown() }
            tap("Shot 1")
            sleep(1)
            picture("editor-autoframe-laeuft-\(look)")
            tap("Alle Shots")
            sleep(1)
            if look == .large { app.swipeUp() }
            picture("uebersicht-laeuft-\(look)")
        }

        // The message about it on the narrowest screen, in large text.
        launch(file: file, holdAutoframe: 2, look: .large, width: 320)
        openFirstProject()
        XCTAssert(app.buttons["Shot 1"].waitForExistence(timeout: 20))
        app.swipeUp()
        card.tap()
        wait("the third Shot on a narrow screen", timeout: 60) { progress.label == "Autoframe: Shot 3 von 6" }
        app.swipeDown()
        tap("Shot 1")
        let cancel = app.buttons["Autoframe abbrechen"].firstMatch
        XCTAssert(cancel.waitForExistence(timeout: 20) && picture.exists)
        sleep(1)
        XCTAssertLessThan(cancel.frame.height, 50)
        XCTAssertLessThanOrEqual(max(cancel.frame.maxX, progress.frame.maxX), app.buttons["bar-switch"].frame.minX)
        picture("editor-autoframe-laeuft-320")
    }

    private func audit() throws {
        guard !hasFailed else { return }
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait]) { issue in
            // Because its text changes often, the audit takes it for something to tap.
            issue.auditType == .hitRegion && ["Autoframe: Shot", "Autoframe sucht in Shot"].contains { issue.element?.label.hasPrefix($0) == true }
        }
    }

    func testAccessibility() throws {
        try open(holdAutoframe: 2)
        card.tap()
        wait("the third Shot", timeout: 60) { progress.label == "Autoframe: Shot 3 von 6" }
        try audit()
        tap("Shot 2")
        XCTAssert(picture.waitForExistence(timeout: 10))
        try audit()
        try letAutoframeGoOn()
        kept("the result", timeout: 60) { $0[1].mode == "autoframe" }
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
