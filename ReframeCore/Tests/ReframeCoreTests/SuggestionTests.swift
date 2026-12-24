// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

private func suggestion(_ shot: Range<Int>, _ cx: Double = 0.7, movement: CropPath? = nil) -> Suggestion {
    Suggestion(shot: shot, crop: KeyCrop(cx: cx, cy: 0.5, s: 1), confidence: 0.3, doubts: [.onlyOneFits, .cameraMoves], movement: movement)
}

/// What suggestions do to a Project.
struct SuggestionTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let list = ShotList(range: 0 ..< 100, cuts: [30, 60])
    let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 1))

    @Test func allShotsButThoseChangedByHand() {
        let edited = list.dragged(1, x: 0.1, y: 0, with: formula)
        #expect(edited.forAutoframe == [0 ..< 30, 60 ..< 100])
        // Even if the user changed the Shot after the run had begun.
        let result = edited.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60), suggestion(60 ..< 100, 0.2)])
        #expect(result[1] == edited[1])
        #expect(result.map(\.mode) == [.autoframe, .manual, .autoframe])
        #expect(result[0].framing.path == CropPath(still: KeyCrop(cx: 0.7, cy: 0.5, s: 1)) && result[2].framing.path.start.cx == 0.2)
        #expect(!result[0].isChangedByHand && result[0].isUnsure && result[0].doubts == [.onlyOneFits, .cameraMoves] && !result[1].isUnsure)
        // What was there before is still in its Mode.
        #expect(result[0].framing(in: .manual) == .centred)
        // A second run may replace the first.
        #expect(result.forAutoframe == edited.forAutoframe)
        // A finger takes the "?" away.
        #expect(!result.dragged(0, x: 0.01, y: 0, with: formula)[0].isUnsure)
    }

    @Test func theUserAsksForOneShot() {
        let edited = list.dragged(1, x: 0.1, y: 0, with: formula)
        let result = edited.withSuggestions([suggestion(30 ..< 60)], asked: 30 ..< 60)
        #expect(result[1].mode == .autoframe && result[1].framing.path.start.cx == 0.7 && result[1].isChangedByHand)
        #expect(result[1].framing(in: .manual) == edited[1].framing)
        #expect(result[0] == edited[0] && result[2] == edited[2])
    }

    @Test func aMovementWaitsUntilItIsAskedFor() {
        let result = list.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60)])
        #expect(result[0].mode == .autoframe && result[0].isMovementPossible && result[0].framing(in: .movement)?.path == path)
        #expect(!result[1].isMovementPossible && result[1].framing(in: .movement) == nil)
        // The next run may find none.
        let again = result.withSuggestions([suggestion(0 ..< 30)])
        #expect(!again[0].isMovementPossible && again[0].framing(in: .movement) == nil)
        // One that the user has made stays, also when he asks for a new suggestion.
        let own = Framing(path: CropPath(start: KeyCrop(cx: 0.4, cy: 0.5, s: 1), end: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))
        let made = list.withFraming(own, in: .movement, at: 0).withSuggestions([suggestion(0 ..< 30, movement: path)], asked: 0 ..< 30)
        #expect(made[0].framing(in: .movement) == own && made[0].mode == .autoframe)
    }

    @Test func shotsThatChangedMeanwhile() {
        let split = list.split(at: 10).joinedWithNext(2)
        #expect(split.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60), suggestion(60 ..< 100), suggestion(200 ..< 300)]) == split)
    }

    @Test func oneStepForUndo() {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        var editor = ProjectEditor(project)
        editor.edit { $0.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60), suggestion(60 ..< 100)]) }
        #expect(editor.project.shots.allSatisfy { $0.isUnsure })
        editor.undo()
        #expect(editor.project == project && !editor.canUndo)
        editor.redo()
        #expect(editor.project.shots.allSatisfy { $0.mode == .autoframe })
    }

    @Test func theFileKeepsThem() throws {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        let before = try project.json()
        project.shots = project.shots.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60)])
        #expect(try Project(json: project.json()) == project)

        // A file from before there were reasons, and a reason this version does not know.
        let old = String(decoding: before, as: UTF8.self).replacingOccurrences(of: #""doubts":[],"#, with: "")
        #expect(!old.contains("doubts"))
        #expect(try Project(json: Data(old.utf8)).shots.allSatisfy { $0.doubts.isEmpty })
        let newer = String(decoding: try project.json(), as: UTF8.self).replacingOccurrences(of: "cameraMoves", with: "tooDark")
        #expect(try String(decoding: Project(json: Data(newer.utf8)).json(), as: UTF8.self) == newer)

        // What another version stored with a Movement goes with it. Alone it would make the file unreadable.
        let eased = String(decoding: try project.json(), as: UTF8.self).replacingOccurrences(of: #""movement":{"#, with: #""movement":{"easing":"bounce","#)
        #expect(eased.contains("bounce"))
        var again = try Project(json: Data(eased.utf8))
        again.shots = again.shots.withSuggestions([suggestion(0 ..< 30)])
        #expect(try Project(json: again.json()) == again)
    }
}
