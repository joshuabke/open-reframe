// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

private func suggestion(_ shot: Range<Int>, _ cx: Double = 0.7, movement: CropPath? = nil) -> Suggestion {
    Suggestion(shot: shot, crop: KeyCrop(cx: cx, cy: 0.5, s: 1), confidence: 0.3, doubts: [.onlyOneFits, .cameraMoves], movement: movement)
}

extension ShotList {
    fileprivate func withSuggestions(_ suggestions: [Suggestion], since start: ShotList, asked: [Range<Int>] = []) -> ShotList {
        withSuggestions(AutoframeResult(suggestions: suggestions), since: start, asked: asked)
    }
}

/// What suggestions do to a Project.
struct SuggestionTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let list = ShotList(range: 0 ..< 100, cuts: [30, 60])
    let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 1))

    @Test func allShotsButThoseChangedByHand() {
        let edited = list.dragged(1, x: 0.1, y: 0, with: formula)
        #expect(edited.forAutoframe == [0 ..< 30, 60 ..< 100])
        let result = edited.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60), suggestion(60 ..< 100, 0.2)], since: edited)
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

    /// Otherwise Autoframe has to look again when the user chooses it.
    @Test func whetherThereIsASuggestion() {
        let first = list.withSuggestions([suggestion(0 ..< 30)], since: list)
        #expect(first[0].hasSuggestion && !first[1].hasSuggestion)
        let manual = first.withMode(.manual, at: 0)
        #expect(manual[0].hasSuggestion && !manual[0].isUnsure && manual.withMode(.autoframe, at: 0)[0].isUnsure)
        // No Subject any more.
        let none = manual.withSuggestions(AutoframeResult(withoutSubject: [0 ..< 30]), since: manual, asked: [0 ..< 30])
        #expect(!none[0].hasSuggestion && none[0].framing(in: .autoframe) != nil)
    }

    @Test func theUserAsksForOneShot() {
        let edited = list.dragged(1, x: 0.1, y: 0, with: formula)
        let result = edited.withSuggestions([suggestion(30 ..< 60)], since: edited, asked: [30 ..< 60])
        #expect(result[1].mode == .autoframe && result[1].framing.path.start.cx == 0.7 && result[1].isChangedByHand)
        #expect(result[1].framing(in: .manual) == edited[1].framing)
        #expect(result[0] == edited[0] && result[2] == edited[2])
    }

    @Test func aMovementWaitsUntilItIsAskedFor() {
        let result = list.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60)], since: list)
        #expect(result[0].mode == .autoframe && result[0].isMovementPossible && result[0].framing(in: .movement)?.path == path)
        #expect(!result[1].isMovementPossible && result[1].framing(in: .movement) == nil)
        // The next run may find none.
        let again = result.withSuggestions([suggestion(0 ..< 30)], since: result)
        #expect(!again[0].isMovementPossible && again[0].framing(in: .movement) == nil)
        // One that the user has made stays, also when he asks for a new suggestion.
        let own = Framing(path: CropPath(start: KeyCrop(cx: 0.4, cy: 0.5, s: 1), end: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))
        let made = list.withFraming(own, in: .movement, at: 0)
        let asked = made.withSuggestions([suggestion(0 ..< 30, movement: path)], since: made, asked: [0 ..< 30])
        #expect(asked[0].framing(in: .movement) == own && asked[0].mode == .autoframe)
        // Also after he went back to the centre, which takes the mark away, and whether the next run finds one or not.
        let centred = made.centred(0)
        for next in [path, nil] {
            #expect(centred.withSuggestions([suggestion(0 ..< 30, movement: next)], since: centred)[0].framing(in: .movement) == own)
        }
        // A suggested one becomes his own as soon as he changes it.
        let taken = result.withMode(.movement, at: 0).dragged(0, x: 0.05, y: 0, of: .start, with: formula)
        let kept = taken.withSuggestions([suggestion(0 ..< 30, movement: path)], since: taken, asked: [0 ..< 30])
        #expect(taken[0].framing(in: .movement)?.path != path && kept[0].framing(in: .movement) == taken[0].framing(in: .movement))
    }

    @Test func anOldSuggestedMovementGoes() throws {
        // The user moves the Crop and splits the Shot, but the Movement is still only a suggestion.
        let split = list.withSuggestions([suggestion(0 ..< 30, movement: path)], since: list).dragged(0, x: 0.1, y: 0, with: formula).split(at: 15)
        let shorter = CropPath(start: path.start, end: KeyCrop(cx: 0.5, cy: 0.5, s: 1))
        for next in [shorter, nil] {
            let result = split.withSuggestions([suggestion(0 ..< 15, movement: next)], since: split, asked: [0 ..< 15])
            #expect(result[0].framing(in: .movement)?.path == next && result[0].isMovementPossible == (next != nil))
            // The other half has not been asked for.
            #expect(result[1] == split[1])
        }
        // The file remembers whose it is.
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        project.shots = split
        let read = try Project(json: project.json()).shots
        #expect(read.withSuggestions([suggestion(0 ..< 15)], since: read, asked: [0 ..< 15])[0].framing(in: .movement) == nil)
    }

    @Test func withoutASubjectNothingOldStays() throws {
        // A Cut was missing: somebody is there only in the first part. The user splits the Shot and runs Autoframe again.
        let first = list.withSuggestions([suggestion(0 ..< 30, movement: path)], since: list)
        let split = first.split(at: 10)
        #expect(split[0].isUnsure && split[1].isUnsure && split[1].isMovementPossible)
        let found = AutoframeResult(suggestions: [suggestion(0 ..< 10)], withoutSubject: [10 ..< 30, 30 ..< 60])
        let result = split.withSuggestions(found, since: split)
        #expect(result[0].isUnsure && !result[1].isUnsure && result[1].confidence == nil && result[1].doubts.isEmpty)
        #expect(!result[1].isMovementPossible && result[1].framing(in: .movement) == nil)
        // Mode and Crop stay, and a Shot that never had a suggestion does not change at all.
        #expect(result[1].mode == .autoframe && result[1].framing == split[1].framing && !result[1].isChangedByHand && result[2] == split[2])

        // One step for undo, together with the suggestions.
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        project.shots = split
        var editor = ProjectEditor(project)
        editor.edit { $0.withSuggestions(found, since: split) }
        #expect(editor.project.shots == result)
        #expect(try Project(json: editor.project.json()) == editor.project)
        editor.undo()
        #expect(editor.project == project && !editor.canUndo)
    }

    /// Autoframe looks again at a Project from before Movement: the Crop is the same, and only the ends of a Movement that
    /// is not switched on are new. That is kept, but undo has nothing to take back.
    @Test func whatNobodySeesIsNoStep() {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        project.shots = list.withSuggestions([suggestion(0 ..< 30)], since: list)
        let again = AutoframeResult(suggestions: [suggestion(0 ..< 30, movement: path)])
        for asked in [[], [0 ..< 30]] {
            var editor = ProjectEditor(project)
            editor.edit { $0.dragged(2, x: 0.1, y: 0, with: formula) }
            editor.undo()
            let isSeen = editor.suggest(again, since: editor.project.shots, asked: asked)
            #expect(!isSeen && !editor.canUndo && editor.canRedo && editor.project.shots[0].framing(in: .movement)?.path == path)
            // It is in the other steps as well.
            editor.redo()
            #expect(editor.project.shots[2].isChangedByHand && editor.project.shots[0].framing(in: .movement)?.path == path)
        }

        // Another place, or another "?", is seen.
        var certain = suggestion(0 ..< 30)
        certain.confidence = 0.9
        for other in [suggestion(0 ..< 30, 0.6), certain, suggestion(30 ..< 60)] {
            var editor = ProjectEditor(project)
            let isSeen = editor.suggest(AutoframeResult(suggestions: [other]), since: project.shots)
            #expect(isSeen && editor.canUndo)
            editor.undo()
            #expect(editor.project == project)
        }
        // So is a "?" that goes. In Manual there is none.
        let nobody = AutoframeResult(withoutSubject: [0 ..< 30])
        var editor = ProjectEditor(project)
        var isSeen = editor.suggest(nobody, since: project.shots)
        #expect(isSeen && editor.canUndo)
        project.shots = project.shots.withMode(.manual, at: 0)
        editor = ProjectEditor(project)
        isSeen = editor.suggest(nobody, since: project.shots, asked: [0 ..< 30])
        #expect(!isSeen && !editor.canUndo && !editor.project.shots[0].hasSuggestion)
    }

    /// The app says how many there are, also when the user has split or joined some of them while Autoframe was at work.
    @Test func onlyShotsThatAreStillThereCount() {
        let none = list.map(\.frames)
        #expect(list.countWithoutSubject(none) == 3)
        #expect(list.split(at: 40).countWithoutSubject(none) == 2)
        #expect(list.joinedWithNext(1).countWithoutSubject(none) == 1)
        #expect(list.dragged(0, x: 0.1, y: 0, with: formula).countWithoutSubject(none) == 2)
        #expect(list.withSuggestions([suggestion(0 ..< 30)], since: list).countWithoutSubject(none) == 2)
    }

    @Test func withoutASubjectTheUserComesFirst() {
        let first = list.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60, movement: path)], since: list)
        let nobody = AutoframeResult(withoutSubject: [0 ..< 30, 30 ..< 60])
        // Moved by hand, before or while Autoframe was at work.
        let moved = first.dragged(0, x: 0.05, y: 0, with: formula)
        for start in [moved, first] {
            let result = moved.withSuggestions(nobody, since: start)
            #expect(result[0] == moved[0] && result[1].confidence == nil)
        }
        // He asks for this Shot: only what was suggested goes.
        let asked = moved.withSuggestions(AutoframeResult(withoutSubject: [0 ..< 30]), since: moved, asked: [0 ..< 30])
        #expect(asked[0].confidence == nil && asked[0].framing(in: .movement) == nil && asked[0].framing == moved[0].framing && asked[0].isChangedByHand)
        #expect(asked[1] == moved[1])
        #expect(moved.withSuggestions(nobody, since: first, asked: [0 ..< 30])[0] == moved[0])
        // His own Movement stays, and so does a suggested one that is switched on.
        let own = first.withMode(.movement, at: 0).dragged(0, x: 0.05, y: 0, of: .start, with: formula).withMode(.autoframe, at: 0)
        #expect(own.withSuggestions(nobody, since: own, asked: [0 ..< 30])[0].framing(in: .movement) == own[0].framing(in: .movement))
        let on = first.withMode(.movement, at: 0)
        let still = on.withSuggestions(nobody, since: on, asked: [0 ..< 30])
        #expect(still[0].mode == .movement && still[0].framing == on[0].framing && still[0].confidence == nil)
    }

    @Test func shotsThatChangedMeanwhile() {
        let split = list.split(at: 10).joinedWithNext(2)
        #expect(split.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60), suggestion(60 ..< 100), suggestion(200 ..< 300)], since: list) == split)
        // The same frames, but the user has moved the Crop. Also in the Shot he had asked for.
        let moved = list.dragged(1, x: 0.1, y: 0, with: formula)
        #expect(moved.withSuggestions([suggestion(30 ..< 60)], since: list, asked: [30 ..< 60]) == moved)
        #expect(moved.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60)], since: list).map(\.mode) == [.autoframe, .manual, .manual])
    }

    @Test func oneStepForUndo() {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        var editor = ProjectEditor(project)
        editor.edit { $0.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60), suggestion(60 ..< 100)], since: project.shots) }
        #expect(editor.project.shots.allSatisfy { $0.isUnsure })
        editor.undo()
        #expect(editor.project == project && !editor.canUndo)
        editor.redo()
        #expect(editor.project.shots.allSatisfy { $0.mode == .autoframe })
    }

    /// What Autoframe looked at belongs to each Shot, so asking for another choice is one step, for this Shot only.
    @Test func everyShotKeepsItsChoice() throws {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        let before = String(decoding: try project.json(), as: UTF8.self)
        #expect(!before.contains("attention") && project.shots.allSatisfy { $0.attention == nil })
        project.shots = project.shots.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60)], since: project.shots)
        #expect(project.shots.map(\.attention) == [.movement, .movement, nil])

        // Even if the Crop is the same.
        var editor = ProjectEditor(project)
        let isSeen = editor.suggest(AutoframeResult(attention: .people, suggestions: [suggestion(0 ..< 30)]), since: project.shots, asked: [0 ..< 30])
        #expect(isSeen && editor.project.shots.map(\.attention) == [.people, .movement, nil])
        #expect(try Project(json: editor.project.json()) == editor.project)
        editor.undo()
        #expect(editor.project == project && !editor.canUndo)

        // Nothing was found: the Crop stays, but that is what he asked for.
        editor = ProjectEditor(project)
        _ = editor.suggest(AutoframeResult(attention: .people, withoutSubject: [0 ..< 30]), since: project.shots, asked: [0 ..< 30])
        #expect(editor.project.shots[0].attention == .people && editor.project.shots[0].framing == project.shots[0].framing && editor.canUndo)

        // In a file from before there was a choice people came first.
        let old = String(decoding: try project.json(), as: UTF8.self).replacingOccurrences(of: #""attention":"movement","#, with: "")
        #expect(!old.contains("attention"))
        #expect(try Project(json: Data(old.utf8)).shots.map(\.attention) == [.people, .people, nil])
    }

    /// Who has switched a Shot alone keeps his choice and the Crop there, whatever is done to all.
    @Test func aRunForAllLeavesASwitchedShotAlone() {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        project.shots = project.shots.withSuggestions(list.map { suggestion($0.frames) }, since: project.shots)
        let start = project.shots, people = AutoframeResult(attention: .people, suggestions: [suggestion(0 ..< 30, 0.2)])
        var editor = ProjectEditor(project)
        let isSeen = editor.suggest(people, since: start, asked: [0 ..< 30], isSwitch: true)
        let switched = editor.project.shots
        #expect(isSeen && switched.map(\.isChangedByHand) == [true, false, false] && switched.forAutoframe == [30 ..< 60, 60 ..< 100])
        let all = AutoframeResult(suggestions: list.map { suggestion($0.frames, 0.6) })
        let after = switched.withSuggestions(all, since: switched)
        #expect(after[0] == switched[0] && after[0].attention == .people && after.map(\.framing.path.start.cx) == [0.2, 0.6, 0.6])
        #expect(switched.allCentred()[0] == switched[0])

        // Undo takes the mark back with the Crop, and so does going back to the centre.
        editor.undo()
        #expect(editor.project.shots == start && !editor.canUndo)
        #expect(!switched.centred(0)[0].isChangedByHand && switched.centred(0).forAutoframe.count == 3)

        // Who only asks for a suggestion has chosen nothing.
        #expect(!start.withSuggestions(people, since: start, asked: [0 ..< 30])[0].isChangedByHand)
        // Nothing was found: in Autoframe the choice is seen on its button, in any other Mode nowhere.
        let nobody = AutoframeResult(attention: .people, withoutSubject: [0 ..< 30])
        #expect(start.withSuggestions(nobody, since: start, asked: [0 ..< 30], isSwitch: true)[0].isChangedByHand)
        #expect(list.withSuggestions(nobody, since: list, asked: [0 ..< 30], isSwitch: true) == list)
    }

    /// The user picks several Shots and wants Autoframe there. The one he has switched alone is set again, but keeps its choice.
    @Test func aRunForPickedShotsKeepsASwitch() throws {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        project.shots = project.shots.withSuggestions(list.map { suggestion($0.frames) }, since: project.shots)
        var editor = ProjectEditor(project)
        _ = editor.suggest(AutoframeResult(attention: .people, suggestions: [suggestion(0 ..< 30, 0.2)]), since: project.shots, asked: [0 ..< 30], isSwitch: true)
        // The second one is by hand and in Autoframe as well, but nobody has chosen there what to look at.
        editor.edit { [formula] in $0.dragged(1, x: 0.1, y: 0, with: formula).withMode(.autoframe, at: 1) }
        let start = try Project(json: editor.project.json()).shots, picked = start.map(\.frames)
        #expect(start.map(\.isChangedByHand) == [true, true, false] && start.ownAttention(of: picked) == [0 ..< 30: .people])
        #expect(start.ownAttention(of: [30 ..< 60]).isEmpty)
        // A finger does not take the choice away, going back to the centre does.
        #expect(start.dragged(0, x: 0.1, y: 0, with: formula).ownAttention(of: picked) == [0 ..< 30: .people])
        #expect(start.centred(0).ownAttention(of: picked).isEmpty)

        let found = AutoframeResult(own: start.ownAttention(of: picked), suggestions: picked.map { suggestion($0, 0.4) })
        let isSeen = editor.suggest(found, since: start, asked: picked)
        #expect(isSeen && editor.project.shots.map(\.framing.path.start.cx) == [0.4, 0.4, 0.4])
        #expect(editor.project.shots.map(\.attention) == [.people, .movement, .movement])
        // Also the next time, and without a Subject.
        #expect(editor.project.shots.ownAttention(of: picked) == [0 ..< 30: .people])
        let nobody = AutoframeResult(own: start.ownAttention(of: picked), withoutSubject: picked)
        #expect(start.withSuggestions(nobody, since: start, asked: picked).map(\.attention) == [.people, .movement, .movement])
        // It was one step.
        editor.undo()
        #expect(editor.project.shots == start)
    }

    /// Format 3 has a time for a Movement, but no choice.
    @Test func aFileOfFormat3() throws {
        var project = Project.sample(length: 200)
        project.finishSearch(cuts: [30])
        let formula = project.formula
        project.shots = project.shots.withSuggestions([suggestion(0 ..< 30)], since: project.shots)
            .withMovement(at: 1, with: formula).timed(1, .start, at: 80, with: formula).withCurve(.linear, at: 1)
        let now = String(decoding: try project.json(), as: UTF8.self)
        #expect(now.contains(#""version":4"#))
        let old = now.replacingOccurrences(of: #""version":4"#, with: #""version":3"#).replacingOccurrences(of: #""attention":"movement","#, with: "")
        let read = try Project(json: Data(old.utf8))
        #expect(read.shots.map(\.attention) == [.people, nil] && read.shots[0].framing == project.shots[0].framing && read.shots[1] == project.shots[1])
        // From then on it says so.
        #expect(try String(decoding: read.json(), as: UTF8.self) == now.replacingOccurrences(of: #""attention":"movement""#, with: #""attention":"people""#))
    }

    /// Back in the centre there is no "?". The suggestion waits in its Mode, with what Autoframe looked at.
    @Test func backToTheCentre() throws {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        let framed = project.shots.withSuggestions([suggestion(0 ..< 30), suggestion(30 ..< 60)], since: project.shots)
        #expect(framed.map(\.isUnsure) == [true, true, false])
        #expect(framed.centred(0).map(\.isUnsure) == [false, true, false] && framed.allCentred().allSatisfy { !$0.isUnsure })
        let again = framed.centred(0).withMode(.autoframe, at: 0)[0]
        #expect(again.isUnsure && again.attention == .movement && again.framing == framed[0].framing)
    }

    @Test func theFileKeepsThem() throws {
        var project = Project.sample(length: 100)
        project.finishSearch(cuts: [30, 60])
        let before = try project.json()
        project.shots = project.shots.withSuggestions([suggestion(0 ..< 30, movement: path), suggestion(30 ..< 60)], since: project.shots)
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
        again.shots = again.shots.withSuggestions([suggestion(0 ..< 30)], since: again.shots)
        #expect(try Project(json: again.json()) == again)
    }
}
