// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Synchronization
import Testing
@testable import ReframeCore

private extension FoundShots {
    /// After the frames before `end`, with `open` frames at the end that are not certain yet.
    init(_ cuts: [Int], in range: Range<Int>, to end: Int, open: Int = 0) {
        let settled = end == range.upperBound ? end : max(range.lowerBound, end - open)
        self.init(range: range, cuts: cuts.filter { range.lowerBound < $0 && $0 < settled }, settled: settled, done: end - range.lowerBound)
    }
}

private extension ProjectEditor {
    var shots: ShotList { project.shots }
    var frames: [Range<Int>] { shots.frames }
    var zooms: [Double] { shots.map(\.framing.zoom) }

    /// As after closing and opening the app, without the steps.
    func reopened() throws -> ProjectEditor { ProjectEditor(try Project(json: project.json())) }
}

private final class Numbers: Sendable { let all = Mutex<[Int]>([]) }

/// Shots are changed while the search for Cuts goes on behind them.
struct SearchBehindTests {
    let range = 0 ..< 900
    var editor = ProjectEditor(.sample(length: 900))

    private func found(_ cuts: [Int], to end: Int, open: Int = 0) -> FoundShots { FoundShots(cuts, in: range, to: end, open: open) }

    @Test mutating func theOpenShotGrowsAndKeepsItsFraming() {
        editor.add(found([100], to: 300))
        #expect(editor.frames == [0 ..< 100, 100 ..< 300] && editor.shots.found == 0 ..< 300 && editor.shots.range == range)
        editor.edit { $0.zoomed(1, to: 2) }
        editor.add(found([100, 450], to: 600))
        #expect(editor.frames == [0 ..< 100, 100 ..< 450, 450 ..< 600] && editor.zooms == [1, 2, 1])
        #expect(editor.shots.map(\.isChangedByHand) == [false, true, false])
        editor.finishSearch(cuts: [100, 450])
        #expect(editor.frames == [0 ..< 100, 100 ..< 450, 450 ..< 900] && editor.zooms == [1, 2, 1] && editor.project.state == .ready)
        editor.undo()
        #expect(editor.frames == [0 ..< 100, 100 ..< 450, 450 ..< 900] && editor.zooms == [1, 1, 1] && !editor.canUndo)
    }

    @Test mutating func aCutWhereAPieceBegins() {
        editor.add(found([], to: 300))
        editor.edit { $0.zoomed(0, to: 2) }
        editor.add(found([300, 600], to: 600))
        #expect(editor.frames == [0 ..< 300, 300 ..< 600] && editor.zooms == [2, 1])
        editor.add(found([300, 600], to: 900))
        #expect(editor.frames == [0 ..< 300, 300 ..< 600, 600 ..< 900] && editor.zooms == [2, 1, 1])
    }

    /// The Shot was changed as a whole before anybody knew of the Cut in its last frames.
    @Test mutating func aCutJustBeforeTheEndOfAPiece() {
        let cuts = [100, 296, 298]
        editor.add(found(cuts, to: 300, open: 7))
        #expect(editor.frames == [0 ..< 100, 100 ..< 300])
        editor.edit { $0.zoomed(1, to: 2) }
        // The user has seen the second one himself.
        editor.edit { $0.split(at: 298) }
        editor.edit { $0.zoomed(2, to: 3) }
        editor.add(found(cuts, to: 600, open: 7))
        #expect(editor.frames == [0 ..< 100, 100 ..< 296, 296 ..< 298, 298 ..< 600] && editor.zooms == [1, 2, 1, 3])
        for _ in 0 ..< 3 { editor.undo() }
        #expect(editor.frames == [0 ..< 100, 100 ..< 296, 296 ..< 298, 298 ..< 600] && editor.zooms == [1, 1, 1, 1] && !editor.canUndo)
    }

    @Test mutating func aPieceInTheMiddleOfAGesture() {
        let formula = editor.project.formula
        editor.add(found([100], to: 300, open: 5))
        // The finger holds the Shot that starts at 100.
        let move = { (x: Double) in { (shots: ShotList) in shots.dragged(shots.index(at: 100)!, x: x, y: 0, with: formula) } }
        editor.gesture(move(0.05))
        editor.add(found([100, 296, 500], to: 600))
        #expect(editor.frames == [0 ..< 100, 100 ..< 296, 296 ..< 500, 500 ..< 600])
        #expect(abs(editor.shots[1].framing.path.start.cx - 0.55) < 1e-12)
        editor.gesture(move(0.1))
        // A search that fails leaves the finger alone.
        editor.update { $0.failSearch() }
        editor.gesture(move(0.2))
        #expect(editor.shots.map(\.framing.path.start.cx).map { ($0 * 100).rounded() } == [50, 70, 50, 50])
        editor.endGesture()
        editor.undo()
        #expect(editor.shots.allSatisfy { $0.framing == .centred && !$0.isChangedByHand } && editor.frames.count == 4 && !editor.canUndo)
        editor.redo()
        #expect((editor.shots[1].framing.path.start.cx * 100).rounded() == 70 && editor.frames.count == 4)
    }

    /// "All Shots" moves what is found later, too, and undo brings all of it back.
    @Test mutating func aPieceWhileAllShotsMove() {
        let formula = editor.project.formula
        editor.add(found([100], to: 300))
        editor.edit { $0.zoomed(0, to: 3) }
        editor.gesture { $0.allDragged(x: 0.1, y: 0, with: formula).allZoomed(to: 1.5) }
        editor.add(found([100, 400], to: 600))
        #expect(editor.zooms == [3, 1.5, 1.5])
        editor.gesture { $0.allDragged(x: 0.2, y: 0, with: formula).allZoomed(to: 2) }
        editor.endGesture()
        editor.add(found([100, 400, 700], to: 900))
        #expect(editor.zooms == [3, 2, 2, 2] && editor.shots.map { ($0.framing.path.start.cx * 100).rounded() } == [50, 70, 70, 70])
        #expect(editor.shots.map(\.isChangedByHand) == [true, false, false, false])
        editor.undo()
        #expect(editor.zooms == [3, 1, 1, 1] && editor.frames.count == 4)
    }

    /// Back to the centre is for what is found later as well, and one step.
    @Test mutating func aPieceAfterAllShotsWentBackToTheCentre() {
        editor.add(found([100], to: 300))
        editor.edit { $0.allZoomed(to: 2) }
        editor.edit { $0.allCentred() }
        editor.add(found([100, 400], to: 600))
        #expect(editor.zooms == [1, 1, 1])
        editor.undo()
        #expect(editor.zooms == [2, 2, 2])
    }

    /// The last Shot counts as soon as its end is known, also if that is where it ended before: "Mehr" counts the similar
    /// Shots again when this changes.
    @Test mutating func theLastShotCanBeComparedWhenTheSearchIsOver() {
        editor.add(found([100, 400], to: 600))
        #expect(editor.project.comparable(to: 0) == [0 ..< 100, 100 ..< 400])
        #expect(editor.project.comparable(to: 400) == editor.frames)
        editor.add(found([100, 400, 700], to: 900))
        let (frames, before) = (editor.frames, editor.project.comparable(to: 0))
        #expect(before == [0 ..< 100, 100 ..< 400, 400 ..< 700])
        editor.finishSearch(cuts: [100, 400, 700])
        #expect(editor.frames == frames && editor.project.comparable(to: 0) == frames)
    }

    /// Every Shot there is was changed by hand. What will be found still follows.
    @Test mutating func allShotsWhenOnlyTheRestIsLeft() {
        editor.add(found([], to: 300))
        editor.edit { $0.zoomed(0, to: 3) }
        #expect(editor.shots.zoomOfAll(seenAt: 0) == 1)
        editor.edit { $0.allZoomed(to: 2) }
        #expect(editor.shots.zoomOfAll(seenAt: 0) == 2 && editor.zooms == [3])
        editor.add(found([300], to: 600))
        #expect(editor.zooms == [3, 2])
    }

    @Test mutating func aPieceBetweenUndoAndRedo() {
        editor.add(found([100, 200], to: 300))
        editor.edit { $0.joinedWithNext(0) }
        editor.edit { $0.split(at: 50) }
        editor.edit { $0.zoomed(1, to: 2) }
        for _ in 0 ..< 3 { editor.undo() }
        editor.add(found([100, 200, 400], to: 600))
        #expect(editor.frames == [0 ..< 100, 100 ..< 200, 200 ..< 400, 400 ..< 600] && !editor.canUndo)
        for _ in 0 ..< 3 { editor.redo() }
        #expect(editor.frames == [0 ..< 50, 50 ..< 200, 200 ..< 400, 400 ..< 600] && editor.zooms == [1, 2, 1, 1] && !editor.canRedo)
        editor.finishSearch(cuts: [100, 200, 400, 800])
        for _ in 0 ..< 3 { editor.undo() }
        #expect(editor.shots == ShotList(range: range, cuts: [100, 200, 400, 800]))
    }

    /// The user has split a Shot where the search finds a Cut later. That step does nothing any more.
    @Test mutating func theUserWasFaster() {
        editor.add(found([], to: 300, open: 5))
        editor.edit { $0.split(at: 298) }
        editor.edit { $0.zoomed(0, to: 2) }
        editor.add(found([298], to: 600))
        #expect(editor.frames == [0 ..< 298, 298 ..< 600] && editor.zooms == [2, 1])
        editor.undo()
        #expect(editor.frames == [0 ..< 298, 298 ..< 600] && editor.zooms == [1, 1] && !editor.canUndo)
        // The same the other way round.
        editor = ProjectEditor(.sample(length: 900))
        editor.add(found([], to: 300, open: 5))
        editor.edit { $0.split(at: 298) }
        editor.undo()
        editor.add(found([298], to: 600))
        #expect(editor.frames == [0 ..< 298, 298 ..< 600] && !editor.canUndo && !editor.canRedo)
    }

    @Test mutating func theRestIsNotChangedByItself() {
        let untouched = editor.project
        for _ in 0 ..< 2 {
            let before = editor.shots
            editor.edit { $0.zoomed($0.count - (before.found.isEmpty ? 1 : 0), to: 2) }
            editor.edit { $0.split(at: 700) }
            editor.edit { $0.joinedWithNext($0.count - 1) }
            editor.edit { $0.centred($0.count) }
            #expect(editor.shots == before && !editor.canUndo && !before.canSplit(at: 700))
            editor.add(found([100], to: 300))
        }
        #expect(untouched.shots.found.isEmpty && untouched.shots.range == range)
        #expect(editor.shots.index(at: 299) == 1 && editor.shots.index(at: 300) == nil && editor.shots.index(at: -1) == nil)
        // What is behind the Shots is shown as it will be.
        editor.edit { $0.zoomed(1, to: 3).allZoomed(to: 2) }
        #expect(editor.project.crop(at: 800).h == 0.5 && editor.project.crop(at: 299).h == 1.0 / 3 && editor.project.crop(at: 5000).h == 0.5)
    }

    /// The app is closed after a piece was finished, before or after the Project was saved.
    @Test mutating func aRestartLosesNothingAndAddsNothingTwice() throws {
        let cuts = [100, 200, 297, 450, 598, 700]
        editor.update { $0.startSearch(in: $0.range) }
        editor.add(found(cuts, to: 300, open: 7))
        editor.edit { $0.joinedWithNext(0) }
        editor.edit { $0.split(at: 250) }
        editor.edit { $0.zoomed(0, to: 2) }
        editor.edit { $0.zoomed(2, to: 3) }
        let saved = try editor.reopened()
        #expect(saved.project == editor.project && saved.project.state == .searchingForCuts)
        for restarted in [0, 1] {
            var editor = saved
            // The pass says again what it had found, once or twice, and then goes on.
            editor.add(found(cuts, to: 300, open: 7))
            #expect(editor.project == saved.project)
            if restarted == 0 { editor.add(found(cuts, to: 600, open: 5)) }
            editor = try editor.reopened()
            editor.add(found(cuts, to: 600, open: 5))
            // Pieces that come too late say nothing new.
            editor.add(found(cuts, to: 300, open: 7))
            #expect(editor.shots.found == 0 ..< 600)
            editor = try editor.reopened()
            editor.finishSearch(cuts: cuts)
            #expect(editor.frames == [0 ..< 200, 200 ..< 250, 250 ..< 297, 297 ..< 450, 450 ..< 598, 598 ..< 700, 700 ..< 900])
            #expect(editor.zooms == [2, 1, 3, 1, 1, 1, 1])
            #expect(try editor.reopened().project == editor.project)
        }
    }

    @Test mutating func aSearchThatFailsAndGoesOn() throws {
        editor.add(found([100, 400], to: 600))
        editor.edit { $0.zoomed(2, to: 2) }
        editor.update { $0.failSearch() }
        #expect(editor.project.state == .failed && editor.frames.count == 3 && editor.canUndo)
        editor.edit { $0.split(at: 50) }
        editor.update { $0.startSearch(in: $0.range) }
        #expect(editor.project.state == .searchingForCuts && editor.frames.count == 4 && editor.canUndo)
        editor.finishSearch(cuts: [100, 400, 800])
        #expect(editor.frames == [0 ..< 50, 50 ..< 100, 100 ..< 400, 400 ..< 800, 800 ..< 900] && editor.zooms == [1, 1, 1, 2, 1])
    }

    @Test mutating func filmsOfOnePiece() {
        editor = ProjectEditor(.sample(length: 40))
        editor.add(FoundShots([20], in: 0 ..< 40, to: 40))
        editor.edit { $0.zoomed(1, to: 2) }
        editor.finishSearch(cuts: [20])
        #expect(editor.frames == [0 ..< 20, 20 ..< 40] && editor.canUndo && editor.project.state == .ready)
        // The last piece has one frame, and that is a Shot.
        editor = ProjectEditor(.sample(length: 301))
        editor.add(FoundShots([300], in: 0 ..< 301, to: 300, open: 1))
        editor.edit { $0.zoomed(0, to: 2) }
        editor.add(FoundShots([300], in: 0 ..< 301, to: 301))
        #expect(editor.frames == [0 ..< 300, 300 ..< 301] && editor.zooms == [2, 1])
    }

    // MARK: Another Range

    @Test mutating func anotherRangeInTheMiddleOfTheSearch() throws {
        editor = ProjectEditor(.sample(length: 2000))
        editor.update { $0.startSearch(in: 1000 ..< 1900) }
        let old = FoundShots([1100, 1297], in: 1000 ..< 1900, to: 1300, open: 6)
        editor.add(old)
        editor.edit { $0.zoomed(1, to: 2).allZoomed(to: 1.5) }
        editor.update { $0.startSearch(in: 500 ..< 1700) }
        // What the old search still says does not count.
        let before = editor.project
        editor.add(FoundShots([1100, 1297, 1500], in: 1000 ..< 1900, to: 1600))
        #expect(editor.project == before)

        let cuts = [650, 999, 1000, 1100, 1297, 1500]
        editor.add(FoundShots(cuts, in: 500 ..< 1700, to: 800))
        #expect(editor.frames == [500 ..< 650, 650 ..< 800] && editor.zooms == [1.5, 1.5])
        editor = try editor.reopened()
        // Not certain yet whether the Shot from before goes on in front of its old start.
        editor.add(FoundShots(cuts, in: 500 ..< 1700, to: 1001, open: 2))
        #expect(editor.shots.found == 500 ..< 999)
        editor = try editor.reopened()
        editor.add(FoundShots(cuts, in: 500 ..< 1700, to: 1100))
        #expect(editor.frames == [500 ..< 650, 650 ..< 999, 999 ..< 1000, 1000 ..< 1100, 1100 ..< 1300])
        editor = try editor.reopened()
        editor.finishSearch(cuts: cuts)
        #expect(editor.frames == [500 ..< 650, 650 ..< 999, 999 ..< 1000, 1000 ..< 1100, 1100 ..< 1297, 1297 ..< 1500, 1500 ..< 1700])
        #expect(editor.zooms == [1.5, 1.5, 1.5, 1.5, 2, 1.5, 1.5])
    }

    /// Everything is certain up to the first frame of the Shot from before, and the frame in front of it is a Shot.
    @Test(arguments: [false, true]) func aCutOneFrameBeforeTheOldShot(_ isReopened: Bool) throws {
        var editor = ProjectEditor(.sample(length: 900))
        editor.update { $0.startSearch(in: 500 ..< 800) }
        editor.finishSearch(cuts: [])
        editor.edit { $0.zoomed(0, to: 2) }
        editor.update { $0.startSearch(in: 0 ..< 900) }
        for (cuts, frames) in [([499, 500], [0 ..< 499, 499 ..< 500, 500 ..< 900]), ([499], [0 ..< 499, 499 ..< 900])] {
            var editor = editor
            editor.add(found(cuts, to: 505, open: 5))
            #expect(editor.shots.found == 0 ..< 499)
            if isReopened { editor = try editor.reopened() }
            editor.finishSearch(cuts: cuts)
            #expect(editor.frames == frames && editor.zooms.last == 2)
        }
    }

    /// There is no Cut between a Shot of the new search and one of the old. If only one was changed, that one decides. If
    /// both were, none is thrown away.
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)]) func theNewSearchMeetsTheOldOne(_ isNewChanged: Bool, _ isOldChanged: Bool) {
        var editor = ProjectEditor(.sample(length: 900))
        editor.update { $0.startSearch(in: 500 ..< 800) }
        editor.finishSearch(cuts: [600])
        if isOldChanged { editor.edit { $0.zoomed(0, to: 2) } }
        editor.update { $0.startSearch(in: 0 ..< 900) }
        editor.add(found([350, 600], to: 400))
        if isNewChanged { editor.edit { $0.zoomed(1, to: 3) } }
        editor.finishSearch(cuts: [350, 600])
        if isNewChanged && isOldChanged {
            #expect(editor.frames == [0 ..< 350, 350 ..< 500, 500 ..< 600, 600 ..< 900] && editor.zooms == [1, 3, 2, 1])
        } else {
            #expect(editor.frames == [0 ..< 350, 350 ..< 600, 600 ..< 900] && editor.zooms == [1, isNewChanged ? 3 : isOldChanged ? 2 : 1, 1])
        }
    }

    /// Whatever parts were searched before, and however far: without changes by the user the Shots are those of one search.
    @Test func anyRangesOneAfterTheOther() throws {
        var numbers = SeededNumbers(state: 11)
        for round in 0 ..< 400 {
            let length = 3000, cuts = Set((0 ..< 25).map { _ in Int.random(in: 1 ..< length, using: &numbers) }).sorted()
            var editor = ProjectEditor(.sample(length: length))
            for _ in 0 ..< Int.random(in: 1 ... 5, using: &numbers) {
                let start = Int.random(in: 0 ..< length - 1, using: &numbers), part = start ..< Int.random(in: start + 1 ... length, using: &numbers)
                editor.update { $0.startSearch(in: part) }
                for _ in 0 ..< Int.random(in: 0 ... 4, using: &numbers) {
                    let end = min(part.lowerBound + 300 * Int.random(in: 1 ... 8, using: &numbers), part.upperBound)
                    editor.add(FoundShots(cuts, in: part, to: end, open: Int.random(in: 0 ... 40, using: &numbers)))
                    if Bool.random(using: &numbers) { editor = try editor.reopened() }
                }
                if Int.random(in: 0 ..< 4, using: &numbers) == 0 { editor.finishSearch(cuts: cuts.filter { part.lowerBound < $0 && $0 < part.upperBound }) }
            }
            let range = editor.project.range
            editor.finishSearch(cuts: cuts.filter { range.lowerBound < $0 && $0 < range.upperBound })
            guard editor.shots == ShotList(range: range, cuts: cuts) else {
                Issue.record("round \(round): \(editor.frames) in \(range) with \(cuts)")
                return
            }
        }
    }

    // MARK: Suggestions

    /// Autoframe has looked at both sides of a Cut that nobody knew of. That Shot has an end, because the user has split there.
    @Test mutating func aCutInTheShotAutoframeLooksAt() {
        let cuts = [100, 296]
        editor.add(found(cuts, to: 300, open: 7))
        editor.edit { $0.split(at: 298) }
        let start = editor.shots
        #expect(editor.frames == [0 ..< 100, 100 ..< 298, 298 ..< 300])
        editor.add(found(cuts, to: 600, open: 7))
        #expect(editor.frames == [0 ..< 100, 100 ..< 296, 296 ..< 298, 298 ..< 600])
        let crop = KeyCrop(cx: 0.7, cy: 0.5, s: 1)
        let late = AutoframeResult(suggestions: [Suggestion(shot: 100 ..< 298, crop: crop, confidence: 0.9, doubts: [])])
        #expect(editor.shots.withSuggestions(late, since: start, asked: [100 ..< 298]) == editor.shots)
        // The one next to it is still the same.
        let other = AutoframeResult(suggestions: [Suggestion(shot: 0 ..< 100, crop: crop, confidence: 0.9, doubts: [])])
        #expect(editor.shots.withSuggestions(other, since: start, asked: [0 ..< 100]).map(\.mode) == [.autoframe, .manual, .manual, .manual])
    }

    /// Autoframe was asked for the open Shot.
    @Test(arguments: [false, true]) mutating func theSuggestionForAShotThatGrows(_ isMovementOn: Bool) throws {
        let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 1))
        let result = AutoframeResult(suggestions: [
            Suggestion(shot: 100 ..< 300, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.3, doubts: [.onlyOneFits], movement: path),
        ])
        // Nothing can be asked before there are Shots, and the rest never gets a suggestion that new Shots would have then.
        #expect(editor.shots.forAutoframe.isEmpty)
        let everything = AutoframeResult(suggestions: [Suggestion(shot: range, crop: path.start, confidence: 0.3, doubts: [])], withoutSubject: [range])
        #expect(editor.shots.withSuggestions(everything, since: editor.shots, asked: [range]) == editor.shots)

        editor.add(found([100], to: 300, open: 5))
        let start = editor.shots
        editor.edit { $0.withSuggestions(result, since: start, asked: [100 ..< 300]) }
        if isMovementOn { editor.edit { $0.withMode(.movement, at: 1) } }
        let suggested = editor.shots[1]
        // A Cut just before the end of the piece, and one that is found in what is new.
        for cuts in [[100, 297], [100, 500]] {
            var editor = editor
            editor.add(found(cuts, to: 600, open: 5))
            editor = try editor.reopened()
            let (shot, next) = (editor.shots[1], editor.shots[2])
            #expect(shot.frames == 100 ..< cuts[1] && shot.framing == suggested.framing && shot.mode == suggested.mode)
            #expect(shot.doubts == [.onlyOneFits] && shot.confidence == 0.3 && shot.isUnsure == !isMovementOn)
            // The ends of the Movement fit the frames Autoframe has seen. One that is on stays: it is what the user sees.
            #expect(shot.isMovementPossible == (isMovementOn || cuts[1] == 297) && (shot.framing(in: .movement) != nil) == shot.isMovementPossible)
            #expect(next.confidence == nil && next.doubts.isEmpty && !next.isMovementPossible && next.framing(in: .autoframe) == nil && next.framing == .centred)
        }
        // It came too late: the Shot is not the one Autoframe has seen. Neither is one without a Subject.
        editor.undo()
        if isMovementOn { editor.undo() }
        editor.add(found([100], to: 600, open: 5))
        for late in [result, AutoframeResult(withoutSubject: [100 ..< 300])] {
            #expect(editor.shots.withSuggestions(late, since: start, asked: [100 ..< 300]) == editor.shots)
        }
        // Undo brings back the Shot as it would be without the suggestion, redo the one that has grown.
        editor.redo()
        #expect(editor.shots[1].frames == 100 ..< 600 && editor.shots[1].isUnsure && !editor.shots[1].isMovementPossible)
        // Without a Subject now: the "?" goes, the Crop stays, and it goes on growing.
        let now = editor.shots
        editor.edit { $0.withSuggestions(AutoframeResult(withoutSubject: [100 ..< 600]), since: now) }
        editor.finishSearch(cuts: [100])
        #expect(editor.frames == [0 ..< 100, 100 ..< 900] && !editor.shots[1].isUnsure && editor.shots[1].framing == now[1].framing)
        editor.undo()
        #expect(editor.frames == [0 ..< 100, 100 ..< 900] && editor.shots[1].isUnsure)
    }

    // MARK: Files

    /// Stored by the first version in the middle of a search: it did not say how far that was.
    @Test func aFileFromBefore() throws {
        let old = { (change: (NSMutableDictionary) -> Void) in
            var project = Project.sample(length: 900)
            project.finishSearch(cuts: [300, 600])
            let json = try JSONSerialization.jsonObject(with: project.json(), options: .mutableContainers) as! NSMutableDictionary
            (json["version"], json["searchedAhead"], json["state"]) = (1, nil, "searchingForCuts")
            for shot in json["shots"] as! [NSMutableDictionary] { shot["unsearched"] = nil }
            change(json)
            return try Project(json: JSONSerialization.data(withJSONObject: json))
        }
        // The first search: one Shot for everything.
        var project = try old { json in
            (json["searched"], json["shots"]) = (nil, [(json["shots"] as! [NSMutableDictionary])[0]])
            (json["shots"] as! [NSMutableDictionary])[0]["end"] = 900
        }
        #expect(project.shots == Project.sample(length: 900).shots)
        // After another part was picked: 300 to 600 is known.
        project = try old { $0["searched"] = [300, 600] }
        project.add(found([100, 400], to: 300))
        #expect(project.shots.frames == [0 ..< 100, 100 ..< 299])
        project.finishSearch(cuts: [100, 400, 700])
        #expect(project.shots.frames == [0 ..< 100, 100 ..< 700, 700 ..< 900])
        // Every version can say that it is over.
        project = try old { json in
            json["state"] = "ready"
            (json["shots"] as! [NSMutableDictionary])[2]["unsearched"] = true
        }
        #expect(project.shots == ShotList(range: range, cuts: [300, 600]))
    }

    @Test func unknownFieldsOfTheRestSurvive() throws {
        var project = Project.sample(length: 900)
        project.add(found([100], to: 300))
        let json = try JSONSerialization.jsonObject(with: project.json(), options: .mutableContainers) as! NSMutableDictionary
        (json["shots"] as! [NSMutableDictionary])[2]["title"] = "later"
        let again = try Project(json: JSONSerialization.data(withJSONObject: json))
        #expect(again.shots.found == 0 ..< 300)
        #expect(try JSONSerialization.jsonObject(with: again.json()) as? NSDictionary == json)
    }

    // MARK: Everything at once

    /// What the user should see, in the simplest words: the frames where a Shot starts, and its zoom.
    private struct Expected: Equatable {
        struct Look: Equatable { var zoom = 1.0, isByHand = false }
        var looks = [0: Look()]
        var rest = 1.0

        var starts: [Int] { looks.keys.sorted() }
        func start(at frame: Int) -> Int { starts.last { $0 <= frame }! }

        mutating func add(_ cuts: [Int]) { for cut in cuts where looks[cut] == nil { looks[cut] = Look(zoom: rest) } }
    }

    /// Changes, undo, redo, gestures, restarts and pieces in any order. After every step the Shots are the expected ones, and
    /// without the changes they are those of a search nobody disturbed.
    @Test(arguments: 1 ... 60) func anythingInAnyOrder(_ seed: Int) throws {
        var numbers = SeededNumbers(state: UInt64(seed) &* 7919)
        let length = 3000, range = 0 ..< length
        // Some of them where pieces begin and end.
        let cuts = Set((0 ..< 20).map { _ in Int.random(in: 1 ..< length, using: &numbers) }
            + (0 ..< 6).map { _ in 300 * Int.random(in: 1 ... 9, using: &numbers) + Int.random(in: -6 ... 1, using: &numbers) }).sorted()
        var editor = ProjectEditor(.sample(length: length))
        var (now, past, future, gesture) = (Expected(), [Expected](), [Expected](), Expected?.none)
        var (end, settled) = (0, 0)

        func spread(_ cuts: [Int]) {
            let change = { (list: inout Expected) in
                list.add(cuts)
                // Nothing is left that could look like this.
                if end == length { list.rest = 1 }
            }
            change(&now)
            if gesture != nil { change(&gesture!) }
            for index in past.indices { change(&past[index]) }
            for index in future.indices { change(&future[index]) }
            let present = gesture ?? now
            past = past.indices.filter { past[$0] != ($0 + 1 < past.count ? past[$0 + 1] : present) }.map { past[$0] }
            future = future.indices.filter { future[$0] != ($0 + 1 < future.count ? future[$0 + 1] : present) }.map { future[$0] }
        }
        func endGesture() {
            guard let start = gesture else { return }
            gesture = nil
            if start != now { (past, future) = (Array((past + [start]).suffix(100)), []) }
        }

        editor.add(FoundShots(cuts, in: range, to: 300))
        (end, settled) = (300, 300)
        spread(cuts.filter { $0 < 300 })
        while end < length || Int.random(in: 0 ..< 30, using: &numbers) > 0 {
            let frame = Int.random(in: 0 ..< end, using: &numbers), zoom = Double(Int.random(in: 2 ... 6, using: &numbers)) / 2
            switch Int.random(in: 0 ..< 14, using: &numbers) {
            case 0, 1:
                guard end < length else { continue }
                let old = settled
                end = min(end + 300, length)
                settled = end == length ? end : max(settled, end - Int.random(in: 0 ... 12, using: &numbers))
                editor.add(FoundShots(cuts, in: range, to: end, open: end - settled))
                spread(cuts.filter { old <= $0 && $0 < settled })
            case 2, 3:
                endGesture()
                editor.edit { $0.split(at: frame) }
                gesture = now
                if now.looks[frame] == nil { now.looks[frame] = now.looks[now.start(at: frame)] }
                endGesture()
            case 4:
                endGesture()
                editor.edit { $0.joinedWithNext($0.index(at: frame)!) }
                gesture = now
                if let next = now.starts.first(where: { $0 > frame }) { now.looks[next] = nil }
                endGesture()
            case 5, 6, 7:
                // A few movements of the fingers. Without the end a piece may come.
                let start = gesture ?? now, shot = start.start(at: frame)
                editor.gesture { $0.zoomed($0.index(at: shot)!, to: zoom) }
                (gesture, now) = (start, start)
                if now.looks[shot]!.zoom != zoom { now.looks[shot] = .init(zoom: zoom, isByHand: true) }
            case 8:
                let start = gesture ?? now
                editor.gesture { $0.allZoomed(to: zoom) }
                (gesture, now) = (start, start)
                if end < length { now.rest = zoom }
                for (frame, look) in now.looks where !look.isByHand { now.looks[frame]!.zoom = zoom }
            case 9:
                editor.endGesture()
                endGesture()
            case 10, 11:
                editor.undo()
                endGesture()
                if let last = past.popLast() {
                    future.append(now)
                    now = last
                }
            case 12:
                editor.redo()
                endGesture()
                if let last = future.popLast() {
                    past.append(now)
                    now = last
                }
            default:
                // The search is broken off and goes on, or says something twice.
                editor.update { $0.failSearch() }
                editor.update { $0.startSearch(in: $0.range) }
                editor.add(FoundShots(cuts, in: range, to: end, open: end - settled))
                editor.add(FoundShots(cuts, in: range, to: 300))
            }
            let shots = editor.shots
            guard shots.map(\.start) == now.starts, shots.found == 0 ..< end, shots.range == range,
                  shots.allSatisfy({ now.looks[$0.start] == .init(zoom: $0.framing.zoom, isByHand: $0.isChangedByHand) }),
                  editor.canRedo == !future.isEmpty, editor.canUndo == (!past.isEmpty || gesture.map { $0 != now } ?? false)
            else {
                Issue.record("expected \(now), got \(shots.map { "\($0.frames) \($0.framing.zoom)" })")
                return
            }
            #expect(try editor.reopened().project == editor.project)
        }
        editor.finishSearch(cuts: cuts)
        #expect(editor.shots.map(\.start) == now.starts)
        guard past.count < 90 else { return }
        editor.endGesture()
        let edited = editor.shots
        while editor.canUndo { editor.undo() }
        #expect(editor.shots == ShotList(range: range, cuts: cuts))
        while editor.canRedo { editor.redo() }
        if future.isEmpty { #expect(editor.shots == edited) }
    }
}

extension CutSearchTests {
    /// After every frame: what is said to be certain is what comes out in the end.
    @Test(arguments: rates) func whatIsCertainStays(_ rate: FrameRate) throws {
        let scenes = [
            Scene(length: 30, look: 1, objects: .fast), Scene(length: 8, look: 2), Scene(length: 7, look: 3),
            Scene(length: 40, look: 4, disturbances: [.flash(at: 10, lasting: 3)]), Scene(length: 40, look: 5, disturbances: [.blackout(at: 10, lasting: 3)]),
            Scene(length: 60, look: 6, disturbances: [.fadeOut(over: 1, black: 20)]), Scene(length: 40, look: 7),
            Scene(length: 40, look: 8, disturbances: [.fadeOut(over: 1, black: 15)]),
        ]
        let shots = try self.pictures(scenes), gap = [SmallPicture(even: 16), SmallPicture(even: 235)]
        // With a black and a white picture between two Shots, and once more as mixtures.
        let pictures = Array(shots[..<38]) + gap + shots[38...] + converted(shots, (24, 25)), whole = cuts(pictures, rate)
        #expect(whole.count >= 14)
        var search = CutSearch(first: 0, rate: rate)
        var (settled, wasOpen, wasWrong) = (0, false, false)
        for picture in pictures {
            search.add(picture)
            #expect(search.settled >= settled && search.settled <= search.next)
            #expect(search.settledCuts == whole.filter { $0 < search.settled }, "after \(search.next)")
            settled = search.settled
            if whole.contains(where: { search.settled <= $0 && $0 < search.next }) { wasOpen = true }
            if search.result != whole.filter({ $0 < search.next }) { wasWrong = true }
        }
        // The end of the pictures so far is not the end of the film.
        #expect(wasOpen && wasWrong)
    }
}

extension FrameSourceTests {
    @Suite(.serialized, .timeLimit(.minutes(3)), .needs(.metal)) struct Behind {
        private func video(_ lengths: [Int]) -> TestVideo {
            var video = TestVideo.constant((25, 1), timescale: 600, count: lengths.reduce(0, +))
            video.scenes = lengths.enumerated().map { Scene(length: $0.element, look: $0.offset + 1, objects: .fast) }
            video.isNumbered = false
            return video
        }

        /// A real pass that is broken off after its first piece. The Shots are changed after every piece, and at the end the
        /// Cuts are those of a pass without an editor.
        @Test func shotsAreChangedWhileThePassRuns() async throws {
            let video = video([290, 8, 3, 8, 280, 9, 4, 48])
            try await video.use { url in
                let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent())
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                let pass = try ProxyPass(source, folder: folder.appendingPathComponent("proxy"))
                let news = Mutex<[FoundShots]>([])
                let first = Task {
                    try await pass.run { if $0 == 400 { withUnsafeCurrentTask { $0?.cancel() } } } found: { found in news.withLock { $0.append(found) } }
                }
                await #expect(throws: CancellationError.self) { try await first.value }
                #expect(news.withLock { $0.map(\.done) } == [300])
                let result = try await pass.run(found: { found in news.withLock { $0.append(found) } })
                #expect(news.withLock { $0.map(\.done) } == [300, 300, 600, 650] && result.cuts == whole.cuts)

                var editor = ProjectEditor(.sample(length: 650))
                for (number, found) in news.withLock({ $0 }).enumerated() {
                    editor.add(found)
                    editor.edit { $0.zoomed($0.count - 1, to: 2 + Double(number)) }
                    editor.edit { $0.split(at: 100 + number) }
                    if number == 1 { editor.undo() }
                }
                editor.finishSearch(cuts: result.cuts)
                // The Shot that was open twice. The Cut that ends it lies just before the end of the piece.
                #expect(editor.shots.first { $0.start == 290 }.map { $0.end == 298 && $0.framing.zoom == 3 } == true)
                let starts = Set(whole.cuts + [0, 100, 102, 103])
                #expect(Set(editor.shots.map(\.start)) == starts)
                while editor.canUndo { editor.undo() }
                #expect(editor.shots == ShotList(range: 0 ..< 650, cuts: whole.cuts))
            }
        }

        /// The piece it is working on goes on where it was.
        @Test func thePassWaits() async throws {
            try await video([200, 150]).use { url in
                let (source, folder) = (try await Source(url: url), url.deletingLastPathComponent())
                let whole = try await ProxyPass(source, folder: folder.appendingPathComponent("whole")).run()
                let brake = PassBrake(), seen = Numbers()
                let proxy = folder.appendingPathComponent("proxy")
                let pass = try ProxyPass(source, folder: proxy)
                let run = { Task { try await pass.run(brake: brake) { done in
                    seen.all.withLock { $0.append(done) }
                    if done == 120 { brake.isOn = true }
                } } }
                let task = run()
                let start = ContinuousClock.now
                while !brake.isOn, ContinuousClock.now - start < .seconds(30) { try await Task.sleep(for: .milliseconds(5)) }
                try await Task.sleep(for: .milliseconds(400))
                #expect(seen.all.withLock(\.last) == 120)
                brake.isOn = false
                let result = try await task.value
                #expect(seen.all.withLock { $0 } == Array(1 ... 350))
                #expect(try result.states() == whole.states())

                // It can be cancelled while it waits.
                try FileManager.default.removeItem(at: proxy)
                let second = run()
                while !brake.isOn, ContinuousClock.now - start < .seconds(60) { try await Task.sleep(for: .milliseconds(5)) }
                second.cancel()
                await #expect(throws: CancellationError.self) { try await second.value }
                #expect(try FileManager.default.contentsOfDirectory(atPath: proxy.path).isEmpty)
            }
        }

        /// Otherwise the film would simply be too short.
        @Test func noExportBeforeTheEndOfTheSearch() async throws {
            try await video([20]).use { url in
                let source = try await Source(url: url)
                var project = Project.sample(length: 20)
                #expect(throws: ExportError.self) { try Export(source, project, size: .social, codec: .h264) }
                project.finishSearch(cuts: [])
                _ = try Export(source, project, size: .social, codec: .h264)
            }
        }
    }
}
