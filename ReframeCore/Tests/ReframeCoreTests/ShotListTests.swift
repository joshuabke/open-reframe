// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Testing
@testable import ReframeCore

/// The same numbers in every run.
struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}

extension ShotList {
    var frames: [Range<Int>] { map(\.frames) }

    /// Without a gap, an overlap or an empty Shot.
    func covers(_ range: Range<Int>) -> Bool {
        var next = range.lowerBound
        for shot in self {
            guard shot.start == next, shot.end > next else { return false }
            next = shot.end
        }
        return next == range.upperBound
    }

    /// As a suggestion does it: without the mark.
    func suggested(_ framing: Framing, at index: Int) -> ShotList {
        let shots = enumerated().map { number, shot in
            var shot = shot
            if number == index { shot.set(framing, in: .autoframe, unknown: nil) }
            return shot
        }
        return ShotList(testing: shots)
    }
}

private func still(_ cx: Double, _ cy: Double = 0.5, _ s: Double = 1, zoom: Double = 1) -> Framing {
    Framing(path: CropPath(still: KeyCrop(cx: cx, cy: cy, s: s)), zoom: zoom)
}

private let movement = Framing(path: CropPath(start: KeyCrop(cx: 0.3, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.7, cy: 0.4, s: 0.6)))

struct ShotListTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let list = ShotList(range: 10 ..< 100, cuts: [30, 31, 60])

    @Test func oneShotBetweenEveryTwoCuts() {
        #expect(list.frames == [10 ..< 30, 30 ..< 31, 31 ..< 60, 60 ..< 100])
        #expect(ShotList(range: 10 ..< 100, cuts: [60, 5, 10, 31, 30, 60, 100, 400]) == list)
        #expect(ShotList(range: 10 ..< 11, cuts: []).frames == [10 ..< 11])
        for shot in list {
            #expect(shot.mode == .manual && !shot.isChangedByHand && shot.confidence == nil)
            #expect(shot.crop(at: shot.start, with: formula) == Crop(cx: 0.5, cy: 0.5, w: formula.w, h: 1))
        }
    }

    @Test func everyFrameHasItsShot() {
        for frame in 10 ..< 100 { #expect(list.index(at: frame).map { list[$0].frames.contains(frame) } == true) }
        #expect(list.index(at: 9) == nil && list.index(at: 100) == nil)
    }

    @Test func splitting() {
        let edited = list.dragged(2, x: 0.1, y: 0, with: formula)
        let split = edited.split(at: 40)
        #expect(split.frames == [10 ..< 30, 30 ..< 31, 31 ..< 40, 40 ..< 60, 60 ..< 100])
        #expect(split[2].framing == edited[2].framing && split[3].framing == edited[2].framing)
        #expect(split[2].isChangedByHand && split[3].isChangedByHand)
        // One frame is enough for a Shot, before and after the Cut.
        #expect(list.split(at: 11).frames[0 ... 1] == [10 ..< 11, 11 ..< 30])
        #expect(list.split(at: 99).frames[3 ... 4] == [60 ..< 99, 99 ..< 100])
        // Where a Shot starts there is a Cut already, the Shot of one frame included.
        for frame in [10, 30, 31, 60, 9, 100, -1] {
            #expect(!list.canSplit(at: frame))
            #expect(list.split(at: frame) == list)
        }
    }

    @Test func joining() {
        let edited = list.dragged(0, x: 0.1, y: 0, with: formula).dragged(1, x: -0.1, y: 0, with: formula)
        #expect(edited.joinedWithNext(0).frames == [10 ..< 31, 31 ..< 60, 60 ..< 100])
        #expect(edited.joinedWithNext(0)[0].framing == edited[0].framing)
        #expect(edited.joinedWithPrevious(1) == edited.joinedWithNext(0))
        #expect(edited.split(at: 20).joinedWithNext(0) == edited)
        #expect(list.joinedWithNext(3) == list && list.joinedWithPrevious(0) == list)
        #expect(list.joinedWithNext(-1) == list && list.joinedWithNext(4) == list && list.joinedWithPrevious(9) == list)
    }

    @Test func theShotsCoverTheRangeAfterAnyEdits() {
        var numbers = SeededNumbers(state: 3)
        var editor = ProjectEditor(.sample(length: 400))
        editor.update { $0.finishSearch(cuts: [40, 41, 200, 399]) }
        for _ in 0 ..< 3000 {
            let (index, frame) = (Int.random(in: -1 ... 8, using: &numbers), Int.random(in: -2 ... 401, using: &numbers))
            switch Int.random(in: 0 ..< 9, using: &numbers) {
            case 0, 1, 2: editor.edit { $0.split(at: frame) }
            case 3: editor.edit { $0.joinedWithNext(index) }
            case 4: editor.edit { $0.joinedWithPrevious(index) }
            case 5: editor.edit { $0.dragged(index, x: 0.1, y: 0, with: formula) }
            case 6: editor.undo()
            case 7: editor.redo()
            default: editor.gesture { $0.split(at: frame) }
            }
            guard editor.project.shots.covers(0 ..< 400) else { Issue.record("a gap"); return }
        }
    }

    // MARK: One Shot

    @Test func draggingMarksOnlyThisShot() {
        let dragged = list.dragged(2, x: 0.1, y: 0, with: formula)
        #expect(abs(dragged[2].framing.path.start.cx - 0.6) < 1e-12 && dragged[2].isChangedByHand)
        #expect(dragged[2].framing.path.start == dragged[2].framing.path.end)
        #expect([0, 1, 3].allSatisfy { dragged[$0] == list[$0] })
        // The largest Crop has no room up and down, and no movement is no change.
        #expect(list.dragged(2, x: 0, y: 0.3, with: formula) == list)
        #expect(list.pinched(2, by: 1) == list && list.zoomed(2, to: 1) == list)
        #expect(list.dragged(7, x: 0.1, y: 0, with: formula) == list)
        #expect(list.dragged(2, x: .nan, y: 0, with: formula) == list && list.pinched(2, by: .nan) == list)
        #expect(list.allDragged(x: 0, y: .nan, with: formula) == list)
    }

    @Test func fingersInAutoframeGoOnInManual() {
        let suggested = list.withFraming(still(0.2), in: .manual, at: 1).suggested(still(0.6, 0.5, 0.8), at: 1)
        for touched in [suggested.dragged(1, x: 0.1, y: 0, with: formula), suggested.zoomed(1, to: 2)] {
            #expect(touched[1].mode == .manual && touched[1].isChangedByHand)
            #expect(touched[1].framing(in: .autoframe) == still(0.6, 0.5, 0.8))
            #expect(touched.withMode(.autoframe, at: 1)[1].framing == still(0.6, 0.5, 0.8))
        }
        #expect(abs(suggested.dragged(1, x: 0.1, y: 0, with: formula)[1].framing.path.start.cx - 0.7) < 1e-12)
        #expect(suggested.dragged(1, x: 0, y: 0, with: formula) == suggested)
    }

    @Test func onlyAMovementHasEnds() {
        let moving = list.withFraming(movement, in: .movement, at: 0)
        let dragged = moving.dragged(0, x: 0.05, y: 0, of: .end, with: formula)[0].framing.path
        #expect(dragged.start == movement.path.start && abs(dragged.end.cx - 0.75) < 1e-12)
        #expect(moving.zoomed(0, to: 2, of: .end)[0].framing.path.start == movement.path.start)
        let manual = list.dragged(0, x: 0.1, y: 0, of: .end, with: formula)[0].framing.path
        #expect(manual.start == manual.end)
        let given = list.withFraming(movement, in: .manual, at: 0)[0].framing.path
        #expect(given == CropPath(still: movement.path.start))
    }

    @Test func changingTheModeLosesNothing() {
        let all = list.withFraming(still(0.3), in: .manual, at: 0).suggested(still(0.6), at: 0).withFraming(movement, in: .movement, at: 0)
        let there = all.withMode(.manual, at: 0)
        #expect(there[0].framing == still(0.3))
        #expect(there.withMode(.autoframe, at: 0)[0].framing == still(0.6))
        #expect(there.withMode(.autoframe, at: 0).withMode(.movement, at: 0) == all)
        // Without a Framing there is nothing to show.
        #expect(list.withMode(.movement, at: 0) == list && list.withMode(.autoframe, at: 0) == list)
    }

    @Test func likeThePreviousShot() {
        let moving = list.withFraming(movement, in: .movement, at: 0).likePrevious(1, with: formula)
        #expect(moving[1].mode == .movement && moving[1].framing == movement && moving[1].isChangedByHand)
        #expect(moving[1].frames == list[1].frames && moving[1].framing(in: .manual) == .centred)
        let suggested = list.suggested(still(0.6), at: 0).likePrevious(1, with: formula)
        #expect(suggested[1].mode == .manual && suggested[1].framing == still(0.6))
        #expect(suggested[1].framing(in: .autoframe) == nil)
        #expect(list.likePrevious(0, with: formula) == list && list.likePrevious(4, with: formula) == list)
    }

    @Test func likeAnotherShot() {
        let edited = list.suggested(still(0.7, zoom: 1.5), at: 0).withFraming(movement, in: .movement, at: 1).dragged(3, x: 0.1, y: 0, with: formula)
        #expect(edited.map(\.frames) == [10 ..< 30, 30 ..< 31, 31 ..< 60, 60 ..< 100])
        // The last one no longer exists, and nobody can be like himself.
        let result = edited.like(0, for: [60 ..< 100, 31 ..< 60, 10 ..< 30, 30 ..< 40], with: formula)
        #expect(result[0] == edited[0] && result[1] == edited[1])
        for index in [2, 3] { #expect(result[index].mode == .manual && result[index].framing == edited[0].framing && result[index].isChangedByHand) }
        #expect(edited.like(1, for: [31 ..< 60], with: formula)[2].framing == edited[1].framing)
        #expect(edited.like(4, for: [31 ..< 60], with: formula) == edited && edited.like(0, for: [], with: formula) == edited)
    }

    @Test func backToTheCentre() {
        let edited = list.withFraming(movement, in: .movement, at: 1).withFraming(still(0.2, zoom: 2), in: .manual, at: 1)
        let centred = edited.centred(1)
        #expect(centred[1].framing == .centred && centred[1].mode == .manual)
        #expect(centred[1].framing(in: .movement) == movement)
        // It counts as untouched again.
        #expect(centred.allDragged(x: 0.1, y: 0, with: formula)[1].framing != .centred)
        #expect(list.centred(1) == list && list.centred(4) == list)
    }

    // MARK: All Shots

    /// In every Mode, but not those that were changed alone, as when all are moved.
    @Test func allShotsBackToTheCentre() {
        let edited = list.allDragged(x: 0.1, y: 0, with: formula).allZoomed(to: 2).suggested(still(0.8), at: 2).dragged(1, x: 0.1, y: 0, with: formula)
        let centred = edited.allCentred()
        #expect(centred[1] == edited[1])
        for index in [0, 2, 3] { #expect(centred[index].framing == .centred && centred[index].mode == .manual && !centred[index].isChangedByHand) }
        #expect(centred[2].framing(in: .autoframe) == still(0.8))
        #expect(list.allCentred() == list && centred.allCentred() == centred)
    }

    @Test func allShotsMoveTogether() {
        let edited = list.dragged(1, x: 0.2, y: 0, with: formula).suggested(still(0.8), at: 2)
        let moved = edited.allDragged(x: 0.1, y: 0, with: formula)
        #expect(moved[1] == edited[1])
        #expect(abs(moved[0].framing.path.start.cx - 0.6) < 1e-12 && abs(moved[3].framing.path.start.cx - 0.6) < 1e-12)
        // This one reaches the edge.
        #expect(abs(moved[2].framing.path.start.cx - (1 - formula.w / 2)) < 1e-12)
        #expect(moved[2].mode == .manual && moved[2].framing(in: .autoframe) == still(0.8))
        #expect(moved.map(\.isChangedByHand) == [false, true, false, false])
        #expect(edited.allDragged(x: 0, y: 0, with: formula) == edited)
    }

    @Test func allShotsHaveOneZoom() {
        let edited = list.zoomed(1, to: 3)
        let zoomed = edited.allZoomed(to: 1.5)
        #expect(zoomed.map(\.framing.zoom) == [1.5, 3, 1.5, 1.5])
        #expect(zoomed.map(\.isChangedByHand) == [false, true, false, false])
        #expect(zoomed.allZoomed(to: 1) == edited)
        #expect(zoomed.zoomOfAll(seenAt: 10) == 1.5)
        #expect(edited.zoomed(0, to: 2).zoomOfAll(seenAt: 10) == 1)
        #expect(ShotList(range: 0 ..< 5, cuts: []).zoomed(0, to: 2).zoomOfAll(seenAt: 10) == nil)
    }

    /// The Shots may have different zooms. The picture on screen must not jump when two fingers begin.
    @Test func zoomingAllBeginsWithTheShotOnScreen() {
        let mixed = list.allZoomed(to: 2).centred(0).zoomed(1, to: 3)
        #expect(mixed.map(\.framing.zoom) == [1, 3, 2, 2])
        #expect(mixed.allPinched(by: 1.1, seenAt: 45).map(\.framing.zoom) == [2.2, 3, 2.2, 2.2])
        #expect(mixed.allPinched(by: 1.1, seenAt: 29).map(\.framing.zoom) == [1.1, 3, 1.1, 1.1])
        // This one stays anyway.
        #expect(mixed.zoomOfAll(seenAt: 30) == 1 && mixed.zoomOfAll(seenAt: 99) == 2)
    }

    /// Shots that went back to the centre are among all again, with a Zoom Factor of their own.
    @Test(arguments: [0, 1]) func movingAllKeepsEveryZoom(_ centred: Int) {
        let mixed = list.allZoomed(to: 1.5).centred(centred), zooms = mixed.map(\.framing.zoom)
        #expect(Set(zooms) == [1, 1.5])
        var editor = ProjectEditor(Project.sample(length: list.range.count))
        editor.update { $0.shots = mixed }
        let gesture = { [formula] (editor: inout ProjectEditor, scale: Double) in
            editor.gesture { $0.allDragged(x: 0.1, y: 0, with: formula).allPinched(by: scale, seenAt: 10) }
        }
        gesture(&editor, 1)
        #expect(editor.project.shots.map(\.framing.zoom) == zooms)
        // The same gesture zooms on the way, and ends without a zoom.
        gesture(&editor, 1.2)
        #expect(Set(editor.project.shots.map(\.framing.zoom)) == [zooms[0] * 1.2])
        gesture(&editor, 1)
        #expect(editor.project.shots == mixed.allDragged(x: 0.1, y: 0, with: formula))
        #expect(mixed.zoomed(0, to: 2).allPinched(by: 1, seenAt: 10) == mixed.zoomed(0, to: 2))
    }

    /// The finger is on one of many pictures. That one follows it, unless it stays.
    @Test func theShotUnderTheFingerLeads() {
        let edited = list.dragged(1, x: 0.1, y: 0, with: formula)
        #expect(edited.leader(seenAt: 45) == edited[2] && edited.leader(seenAt: 30) == edited[0])
        #expect(list.indices.reduce(list) { $0.zoomed($1, to: 2) }.leader(seenAt: 45) == nil)
    }

    /// Four Shots have marks between them as long as they are 4 points wide on average. That one of them is shorter does
    /// not take the marks away from the others.
    @Test func cutsOnTheBarOfTheWholeVideo() {
        #expect(list.cutMarks(on: 90) == [20, 21, 50] && list.cutMarks(on: 180) == [40, 42, 100])
        #expect(list.cutMarks(on: 16).count == 3 && list.cutMarks(on: 15.9).isEmpty && list.cutMarks(on: 0).isEmpty)
        #expect(ShotList(range: 10 ..< 100, cuts: []).cutMarks(on: 90).isEmpty)
    }
}

struct ProjectEditorTests {
    let formula = Project.sample().formula
    var editor = ProjectEditor(.sample())

    init() { editor.update { $0.finishSearch(cuts: [100, 200]) } }

    @Test mutating func aGestureIsOneStep() {
        let before = editor.project.shots
        for step in 1 ... 20 { editor.gesture { [formula] in $0.dragged(0, x: 0.01 * Double(step), y: 0, with: formula) } }
        #expect(abs(editor.project.shots[0].framing.path.start.cx - 0.7) < 1e-12)
        #expect(editor.canUndo)
        editor.endGesture()
        let after = editor.project.shots
        editor.undo()
        #expect(editor.project.shots == before && !editor.canUndo && editor.canRedo)
        editor.redo()
        #expect(editor.project.shots == after && editor.canUndo && !editor.canRedo)
    }

    @Test mutating func aGestureThatComesBackIsNoStep() {
        editor.edit { $0.split(at: 50) }
        editor.undo()
        editor.gesture { [formula] in $0.dragged(0, x: 0.1, y: 0, with: formula) }
        editor.gesture { [formula] in $0.dragged(0, x: 0, y: 0, with: formula) }
        editor.endGesture()
        #expect(!editor.canUndo)
        // Nothing happened, so what was undone can still come back.
        #expect(editor.canRedo)
    }

    @Test mutating func everyEditIsAStepOfItsOwn() {
        let start = editor.project.shots
        editor.gesture { [formula] in $0.allDragged(x: 0.1, y: 0, with: formula) }
        let dragged = editor.project.shots
        // The gesture had no end yet.
        editor.edit { $0.split(at: 50) }
        editor.edit { $0.split(at: 0) }
        editor.undo()
        #expect(editor.project.shots == dragged)
        editor.undo()
        #expect(editor.project.shots == start && !editor.canUndo)
        editor.edit { $0.joinedWithNext(0) }
        #expect(!editor.canRedo)
    }

    @Test mutating func theStepsAreLimited() {
        for frame in 1 ... 120 where frame != 100 { editor.edit { $0.split(at: frame) } }
        var steps = 0
        while editor.canUndo { editor.undo(); steps += 1 }
        #expect(steps == 100)
    }

    @Test mutating func anotherTargetRatioKeepsCentreAndZoomAndTheSteps() throws {
        editor.edit { [formula] in $0.zoomed(0, to: 2).dragged(0, x: 0.1, y: 0.1, with: formula) }
        let shots = editor.project.shots
        editor.update { $0.targetRatio = TargetRatio(1, 1)! }
        #expect(editor.project.shots == shots && editor.canUndo)
        let crop = editor.project.shots[0].crop(at: 0, with: editor.project.formula)
        #expect(abs(crop.cx - 0.6) < 1e-12 && abs(crop.cy - 0.6) < 1e-12 && crop.h == 0.5)
        #expect(abs(crop.w * 16 / 9 - crop.h) < 1e-12)
    }

    @Test mutating func anotherRangeDropsTheSteps() {
        editor.edit { $0.split(at: 50) }
        editor.update { $0.startSearch(in: 20 ..< 250) }
        #expect(!editor.canUndo && !editor.canRedo)
        #expect(editor.project.shots.covers(20 ..< 250))
        // A finger that is still down goes on from there.
        editor.gesture { [formula] in $0.dragged(0, x: 0.1, y: 0, with: formula) }
        editor.update { $0.startSearch(in: 30 ..< 250) }
        #expect(!editor.canUndo && editor.project.shots.covers(30 ..< 250))
    }
}
