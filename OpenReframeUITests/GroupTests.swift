// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import XCTest

/// "Ähnliche" in the overview: picking Groups, moving them right in their pictures, and putting Shots into other Groups.
final class GroupTests: EditorCase {
    /// Group A is 1, 3 and 6, Group B is 2 and 5, and nothing looks like 4.
    private static let pictures: [Int: TestVideo.Picture] = [
        0: .film("schnitt-a"), 1: .film("schnitt-b"), 2: .film("schnitt-a"), 3: .film("k01"), 4: .film("schnitt-b"), 5: .film("schnitt-a"),
    ]

    private func open(look: Look = .dark) throws {
        launch(file: try video(TestVideo(scenes: Array(repeating: 50, count: 6), pictures: Self.pictures), named: "Grachtenfilm_final.mov"), look: look)
        importVideo()
        overview(6)
        tap("Ähnliche")
    }

    private func heading(_ letter: String, _ count: Int) -> XCUIElement { app.buttons["Gruppe \(letter), \(count) Shots"].firstMatch }

    private func shows(_ letter: String, _ count: Int, line: UInt = #line) {
        guard !hasFailed else { return }
        XCTAssert(heading(letter, count).waitForExistence(timeout: 60), "no Group \(letter) with \(count) Shots", line: line)
    }

    /// The numbers of the Shots that are picked.
    private var picked: [Int] { (1 ... 6).filter { app.buttons["Shot \($0)"].isSelected } }

    /// Which Group is stored in every Shot, nil if its look decides.
    private var stored: [Int?] { get throws { try shots.map { $0["group"] as? Int } } }

    func testMovingAGroup() throws {
        try open()
        shows("A", 3)
        shows("B", 2)
        XCTAssert(app.buttons["Shot 4"].exists)
        XCTAssertFalse(app.buttons["Umordnen, In eine andere Gruppe"].isEnabled)
        try audit()

        // One tap picks all of them, and the next one takes a Shot out.
        tap("Shot 3")
        XCTAssertEqual(picked, [1, 3, 6])
        XCTAssertEqual(heading("A", 3).value as? String, "alle gewählt")
        XCTAssert(app.buttons["Shot 3 öffnen"].exists && !app.buttons["Export"].exists)
        tap("Shot 6")
        XCTAssertEqual(picked, [1, 3])
        XCTAssertEqual(heading("A", 3).value as? String, "2 gewählt")
        sleep(1)
        picture("aehnliche-gewaehlt")
        try audit()

        // Right in the picture. It is one step, and no other Shot moves. The button follows the finger, the same ones stay picked.
        XCTAssert(app.buttons["Shot 6 öffnen"].exists)
        push(tile(3), -30)
        XCTAssert(app.buttons["Shot 3 öffnen"].exists)
        XCTAssertEqual(picked, [1, 3])
        saved("the drag") { $0[0].cx > 0.55 && $0[2] == $0[0] && $0[0].isChangedByHand && $0.map(\.cx).filter { $0 == 0.5 }.count == 4 }
        // The tiles say so too: they are drawn again, also in a Group.
        XCTAssertEqual((1 ... 6).filter { (app.buttons["Shot \($0)"].value as? String)?.contains("einzeln geändert") == true }, [1, 3])
        let moved = try placed
        tap("Rückgängig")
        saved("undo") { $0.allSatisfy { $0.cx == 0.5 && !$0.isChangedByHand } }
        tap("Wiederholen")
        saved("redo") { $0 == moved }

        // The way back stays, although nothing is picked any more.
        tap("Fertig, Auswahl aufheben")
        XCTAssertEqual(picked, [])
        text("2 Shots verschoben")
        sleep(4)
        picture("aehnliche-meldung")
        tap("Rückgängig")
        saved("undo by the message") { $0.allSatisfy { $0.cx == 0.5 } }
        text("Verschieben rückgängig gemacht")
        tap("Wiederholen")
        saved("redo by the message") { $0 == moved }

        // What was changed by hand is only picked if the user says so.
        tap("Shot 6")
        XCTAssertEqual(picked, [6])
        heading("A", 3).tap()
        XCTAssertEqual(picked, [1, 3, 6])
        heading("A", 3).tap()
        XCTAssertEqual(picked, [])

        // What is picked goes along to "Einzeln", and there taps add to it.
        tap("Shot 2")
        tap("Einzeln")
        XCTAssertEqual(picked, [2, 5])
        tap("Shot 4")
        XCTAssertEqual(picked, [2, 4, 5])
        tap("Fertig, Auswahl aufheben")
        tap("Ähnliche")

        // The large button opens the one that was tapped last.
        tap("Shot 5")
        tap("Shot 5 öffnen")
        XCTAssert(picture.waitForExistence(timeout: 20))
        XCTAssert(app.buttons["Shot 5"].isSelected)
    }

    func testPuttingShotsIntoOtherGroups() throws {
        try open()
        shows("A", 3)
        tap("Shot 6")
        tap("Shot 1")
        tap("Shot 3")
        XCTAssertEqual(picked, [6])
        let sort = "Umordnen, In eine andere Gruppe"
        tap(sort)
        text("Wohin gehört Shot 6?")
        sleep(1)
        picture("aehnliche-zuordnen")
        try audit()
        // Closing it changes nothing, not even what is picked.
        tap("Schließen")
        XCTAssert(app.staticTexts["Wohin gehört Shot 6?"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(picked, [6])
        XCTAssertEqual(try stored, [nil, nil, nil, nil, nil, nil])

        tap(sort)
        tap("Gruppe B")
        shows("A", 2)
        shows("B", 3)
        // All of them are written down, also the one that is alone.
        wait("the Groups in the file", timeout: 10) {
            guard let all = try? stored.compactMap({ $0 }), all.count == 6 else { return false }
            return all[5] == all[1] && all[4] == all[1] && all[2] == all[0] && Set([all[0], all[1], all[3]]).count == 3
        }
        tap("Rückgängig")
        shows("A", 3)
        tap("Wiederholen")
        shows("B", 3)

        // A Group for two of them alone, and then one that belongs to none.
        tap("Fertig, Auswahl aufheben")
        tap("Shot 2")
        tap("Shot 5")
        tap(sort)
        text("Wohin gehören Shot 2 und 6?")
        tap("Neue Gruppe")
        shows("B", 2)
        tap("Shot 2")
        tap(sort)
        tap("Zu keiner")
        wait("no Group", timeout: 10) { (try? stored[5]) == 0 }

        // It is stored, and "Mehr" goes by it: without it Shot 6 would be there too.
        app.terminate()
        app.launch()
        openFirstProject()
        tap("Ähnliche")
        shows("A", 2)
        tap("Shot 1")
        tap("Shot 1 öffnen")
        XCTAssert(picture.waitForExistence(timeout: 20))
        tap("Mehr")
        words("Auf ähnliche Shots anwenden, 1 gefunden", timeout: 60)
    }

    /// Shots that are found later come into their Groups. Nobody has picked them, so they stay as they are.
    func testGroupsDuringTheSearch() throws {
        launch(file: try video(TestVideo(scenes: [100, 60, 80, 100, 160, 120], pictures: Self.pictures), named: "Grachtenfilm_final.mov"), hold: 400)
        importVideo()
        editorOpensByItself()
        // The last one has no end yet, so nobody knows what it looks like.
        words("von bisher 4")
        tap("Alle Shots")
        tap("Ähnliche")
        shows("A", 2)
        words("Bisher ohne ähnliche")
        XCTAssert(app.descendants(matching: .any)["Ähnliche Shots werden gesucht"].firstMatch.exists)
        picture("aehnliche-suche")
        tap("Shot 1")
        push(tile(1), -30)
        saved("the drag") { $0[0].cx > 0.55 && $0[2] == $0[0] && $0[1].cx == 0.5 }
        let first = try placed[0]
        try Data().write(to: goOn)
        shows("A", 3)
        shows("B", 2)
        XCTAssertEqual(picked, [1, 3])
        saved("the others") { $0.map(\.cx) == [first.cx, 0.5, first.cx, 0.5, 0.5, 0.5] }
        XCTAssert(app.descendants(matching: .any)["Ähnliche Shots werden gesucht"].firstMatch.waitForNonExistence(timeout: 30))
    }

    /// Every look, and the narrowest screen in both sizes of text.
    func testScreens() throws {
        try open()
        shows("A", 3)
        for (look, width) in Look.allCases.map({ ($0, nil) }) + [(.dark, 320 as Int?), (.large, 320)] {
            launch(look: look, width: width)
            openFirstProject()
            tap("Ähnliche")
            let name = "\(look)" + (width.map { "-\($0)" } ?? "")
            shows("A", 3)
            sleep(2)
            picture("aehnliche-\(name)")
            heading("A", 3).tap()
            sleep(1)
            picture("aehnliche-gruppe-\(name)")
            let buttons = ["Alle", "Ähnliche", "Einzeln", "Rückgängig", "Wiederholen", "Fertig, Auswahl aufheben"].map { app.buttons[$0].firstMatch }
            for (left, right) in zip(buttons, buttons.dropFirst()) { XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX + 5, name) }
            XCTAssert(buttons.allSatisfy { $0.frame.width >= 36 && $0.frame.height >= 43 }, name)
            XCTAssertLessThanOrEqual(buttons[5].frame.maxX - buttons[0].frame.minX, CGFloat(width ?? 1000), name)
            tap("Umordnen, In eine andere Gruppe")
            sleep(1)
            picture("aehnliche-zuordnen-\(name)")
            XCTAssert(app.buttons["Schließen"].isHittable && app.buttons["Neue Gruppe"].exists, name)
            if width != nil { try audit() }
        }
    }
}
