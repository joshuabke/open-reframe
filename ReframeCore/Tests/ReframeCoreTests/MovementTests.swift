// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import Testing
@testable import ReframeCore

private func still(_ cx: Double, _ cy: Double = 0.5, zoom: Double = 1) -> Framing {
    Framing(path: CropPath(still: KeyCrop(cx: cx, cy: cy, s: 1)), zoom: zoom)
}

private let own = Framing(path: CropPath(start: KeyCrop(cx: 0.3, cy: 0.5, s: 0.9), end: KeyCrop(cx: 0.6, cy: 0.4, s: 0.6)))
private let found = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.7, cy: 0.5, s: 1))

private let (wide, high) = (16.0 / 9, 9.0 / 16)
private let ratios: [(Double, Double)] = [(wide, high), (wide, 1), (high, wide), (1.5, 0.8), (wide, wide)]

struct MovementTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    let list = ShotList(range: 0 ..< 400, cuts: [150, 155])

    // MARK: What it begins with

    /// Sources of 16:9, upright and nearly square, and the film as narrow, wide or just the same.
    @Test(arguments: ratios) func itBeginsAtThePresentCrop(_ source: Double, _ target: Double) {
        let formula = CropFormula(sourceRatio: source, targetRatio: target, rate: FrameRate(25))
        for framing in [still(0.5), still(0.1, 0.9), still(0.95, 0.3, zoom: 1.7), still(0.5, zoom: 3)] {
            let list = list.withFraming(framing, in: .manual, at: 0).withMovement(at: 0, with: formula)
            let (shot, before) = (list[0], formula.effective(framing.path.start, zoom: framing.zoom))
            #expect(shot.mode == .movement && shot.isChangedByHand && shot.framing(in: .manual) == framing)
            let ends = shot.ends(with: formula)
            #expect(isClose(ends.start, before))
            // The other box is seen beside or inside the first one, and nothing holds it back.
            #expect(abs(ends.end.cx - ends.start.cx) + abs(ends.end.cy - ends.start.cy) + ends.start.w - ends.end.w > 0.05)
            #expect(ends.end.w <= ends.start.w + 1e-12 && shot.movementLimit(with: formula) == nil)
            #expect(shot.framing.zoomValue(of: .end) < Framing.highestZoom + 1e-9)
        }
    }

    @Test func aShortShotBeginsWithLess() {
        // Five frames, and one.
        let short = list.withMovement(at: 1, with: formula)[1], ends = short.ends(with: formula)
        #expect(isClose(ends.start, formula.effective(KeyCrop(cx: 0.5, cy: 0.5, s: 1), zoom: 1)))
        #expect(abs(ends.end.cx - ends.start.cx) / ends.end.w <= 0.5 * 4 / 25 / 1.875 + 1e-9)
        #expect(short.movementLimit(with: formula) == .tooShort)
        let one = list.split(at: 151).withMovement(at: 1, with: formula)[1]
        #expect(one.count == 1 && one.framing.path.start == one.framing.path.end && one.movementLimit(with: formula) == .tooShort)
        #expect(one.crop(at: 150, with: formula) == one.ends(with: formula).start)
    }

    @Test func theOneThatWasThereComesBack() {
        let made = list.withFraming(own, in: .movement, at: 0).withMode(.manual, at: 0)
        #expect(made.withMovement(at: 0, with: formula)[0].framing == own)
        // Its start values as well, whatever happened to the Crop in the other Modes.
        let first = list.withMovement(at: 0, with: formula)
        let back = first.withMode(.manual, at: 0).dragged(0, x: 0.1, y: 0, with: formula).withMovement(at: 0, with: formula)
        #expect(back[0].framing == first[0].framing)
        #expect(first.withMovement(at: 0, with: formula) == first && list.withMovement(at: 9, with: formula) == list)
    }

    /// Autoframe for this Shot, asked for later, does not take away what the user has switched on.
    @Test func autoframeLeavesItAlone() {
        let first = list.withMovement(at: 0, with: formula)
        for movement in [found, nil] {
            let news = AutoframeResult(suggestions: [Suggestion(shot: 0 ..< 150, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.9, doubts: [], movement: movement)])
            let result = first.withSuggestions(news, since: first, asked: 0 ..< 150)
            #expect(result[0].mode == .autoframe && result[0].framing(in: .movement) == first[0].framing)
        }
        // The same for a suggested one that he has switched on.
        let one = Suggestion(shot: 0 ..< 150, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.9, doubts: [], movement: found)
        let on = list.withSuggestions(AutoframeResult(suggestions: [one]), since: list).withMovement(at: 0, with: formula)
        #expect(on[0].framing.path == found)
        #expect(on.withSuggestions(AutoframeResult(withoutSubject: [0 ..< 150]), since: on, asked: 0 ..< 150)[0].framing == on[0].framing)
        var other = one
        other.movement = nil
        #expect(on.withSuggestions(AutoframeResult(suggestions: [other]), since: on, asked: 0 ..< 150)[0].framing(in: .movement)?.path == found)
    }

    // MARK: What is found afterwards

    @Test func whatIsFoundTakesThePlaceOfTheStartValues() {
        let start = list.withMovement(at: 0, with: formula)
        let result = start.withMovement(found, for: 0 ..< 150, since: start)
        #expect(result[0].framing == Framing(path: found) && result[0].mode == .movement && result[1] == start[1] && result[2] == start[2])
        // Nothing happens to a Shot with other Cuts, another Mode, or one that the user has touched.
        for changed in [start.split(at: 70), start.withMode(.manual, at: 0), start.dragged(0, x: 0, y: -0.05, of: .end, with: formula), start.zoomed(0, to: 1.2), start.reversed(0)] {
            #expect(changed != start && changed.withMovement(found, for: 0 ..< 150, since: start) == changed)
        }
    }

    @Test func itIsNoStepOfItsOwn() {
        var project = Project.sample(length: 400)
        project.finishSearch(cuts: [150, 155])
        var editor = ProjectEditor(project)
        let before = editor.project.shots
        editor.edit { [formula] in $0.withMovement(at: 0, with: formula) }
        let start = editor.project.shots
        // Something else meanwhile.
        editor.edit { [formula] in $0.dragged(2, x: 0.1, y: 0, with: formula) }
        editor.complete { $0.withMovement(found, for: 0 ..< 150, since: start) }
        #expect(editor.project.shots[0].framing.path == found && editor.project.shots[2].framing.path.start.cx == 0.6)
        editor.undo()
        #expect(editor.project.shots[0].framing.path == found && editor.project.shots[2] == before[2])
        editor.undo()
        #expect(editor.project.shots == before && !editor.canUndo)
        // What was undone comes back with it, and too late nothing happens.
        editor.redo()
        #expect(editor.project.shots[0].framing.path == found)
        editor.undo()
        editor.complete { $0.withMovement(found, for: 0 ..< 150, since: start) }
        #expect(editor.project.shots == before && editor.canRedo)
    }

    // MARK: Fingers

    @Test func onlyThePickedEndChanges() {
        let start = list.withFraming(own, in: .movement, at: 0).zoomed(0, to: 1.5)
        for end in [Framing.End.start, .end] {
            let other = end == .start ? Framing.End.end : .start
            let changed = start.dragged(0, x: 0.07, y: 0.05, of: end, with: formula).pinched(0, by: 1.3, of: end)
            #expect(changed[0].framing.path[other] == start[0].framing.path[other] && changed[0].framing.path[end] != start[0].framing.path[end])
            #expect(changed[0].framing.zoom == 1.5)
            // There and back.
            let back = start.pinched(0, by: 1.3, of: end).zoomed(0, to: start[0].framing.zoomValue(of: end), of: end)
            #expect(isClose(back[0].ends(with: formula).start, start[0].ends(with: formula).start) && isClose(back[0].ends(with: formula).end, start[0].ends(with: formula).end))
        }
        #expect(start.zoomed(0, to: 2.6).zoomed(0, to: 1.5) == start)
    }

    @Test func turningItRound() {
        let start = list.withFraming(own, in: .movement, at: 0), turned = start.reversed(0)
        #expect(turned[0].framing.path == CropPath(start: own.path.end, end: own.path.start) && turned.reversed(0) == start)
        for frame in 0 ..< 150 { #expect(isClose(turned[0].crop(at: frame, with: formula), start[0].crop(at: 149 - frame, with: formula))) }
        // In another Mode there is nothing to turn round.
        #expect(start.withMode(.manual, at: 0).reversed(0) == start.withMode(.manual, at: 0) && list.reversed(5) == list)
    }

    /// A Cut is found while a finger moves the end. The Shot becomes shorter and keeps what the finger does.
    @Test func aCutDuringTheGesture() {
        var project = Project.sample(length: 600)
        project.add(FoundShots(range: 0 ..< 600, cuts: [], settled: 250, done: 300))
        var editor = ProjectEditor(project)
        editor.edit { [formula] in $0.withMovement(at: 0, with: formula) }
        let before = editor.project.shots[0].framing
        let move = { [formula] (editor: inout ProjectEditor, x: Double) in
            editor.gesture { $0.dragged($0.index(at: 0)!, x: x, y: 0, of: .end, with: formula) }
        }
        move(&editor, -0.02)
        editor.add(FoundShots(range: 0 ..< 600, cuts: [280], settled: 550, done: 600))
        move(&editor, -0.05)
        editor.endGesture()
        let shots = editor.project.shots
        #expect(shots.map(\.frames) == [0 ..< 280, 280 ..< 600] && shots[0].mode == .movement && shots[1].mode == .manual)
        #expect(shots[0].framing.path.start == before.path.start && abs(shots[0].framing.path.end.cx - before.path.end.cx + 0.05) < 1e-12)
        editor.undo()
        #expect(editor.project.shots.count == 2 && editor.project.shots[0].framing == before)
    }

    // MARK: Limits

    @Test func whatHoldsItBack() {
        let limit = { [formula, list] (path: CropPath, zoom: Double, index: Int) in
            list.withFraming(Framing(path: path, zoom: zoom), in: .movement, at: index)[index].movementLimit(with: formula)
        }
        let small = CropPath(start: KeyCrop(cx: 0.45, cy: 0.5, s: 1), end: KeyCrop(cx: 0.6, cy: 0.5, s: 1))
        #expect(limit(small, 1, 0) == nil && limit(CropPath(still: small.start), 1, 0) == nil)
        #expect(limit(small, 1, 1) == .tooShort)
        #expect(limit(CropPath(start: KeyCrop(cx: 0.1, cy: 0.5, s: 1), end: KeyCrop(cx: 0.9, cy: 0.5, s: 1)), 1, 0) == .tooFast)
        // Zoomed in it fits, zoomed out again it does not. The stored ends stay as they are.
        let corner = CropPath(start: KeyCrop(cx: 0.1, cy: 0.5, s: 1), end: KeyCrop(cx: 0.2, cy: 0.5, s: 1))
        #expect(limit(corner, 2, 0) == nil && limit(corner, 1, 0) == .edge)
        #expect(list.withFraming(own, in: .manual, at: 0)[0].movementLimit(with: formula) == nil)
    }

    /// Never faster than the highest speed, always onwards, and no frame changes the speed by more than the curve does.
    @Test(arguments: [0.3, 1, 2]) func itRunsSmoothly(_ zoom: Double) {
        let path = CropPath(start: KeyCrop(cx: 0.02, cy: 0.9, s: 0.9), end: KeyCrop(cx: 0.95, cy: 0.1, s: 0.5))
        for n in [20, 150, 900] {
            let ends = formula.ends(path, zoom: zoom, of: n), width = min(ends.start.w, ends.end.w)
            let steps = (1 ..< n).map { formula.crop(path, zoom: zoom, at: $0, of: n).cx - formula.crop(path, zoom: zoom, at: $0 - 1, of: n).cx }
            #expect(steps.allSatisfy { $0 >= -1e-12 && $0 / width * 25 <= 0.5 + 1e-9 })
            // 5.78 is the strongest acceleration of the curve.
            let most = 5.78 * (ends.end.cx - ends.start.cx) / Double((n - 1) * (n - 1))
            #expect(zip(steps, steps.dropFirst()).allSatisfy { abs($1 - $0) <= most + 1e-12 })
        }
    }

    // MARK: The boxes

    private let picture = CGRect(x: 0, y: 200, width: 390, height: 219.375)
    private func boxes(_ framing: Framing) -> MovementBoxes {
        MovementBoxes(list.withFraming(framing, in: .movement, at: 0)[0].ends(with: formula), on: picture)
    }

    @Test func theFingerTakesTheBoxItIsIn() {
        let apart = boxes(Framing(path: CropPath(start: KeyCrop(cx: 0.3, cy: 0.5, s: 0.8), end: KeyCrop(cx: 0.65, cy: 0.5, s: 0.5))))
        #expect(!apart.start.intersects(apart.end))
        for (box, end) in [(apart.start, Framing.End.start), (apart.end, .end)] {
            for point in [CGPoint(x: box.midX, y: box.midY), CGPoint(x: box.minX + 2, y: box.minY + 2), CGPoint(x: box.maxX - 2, y: box.maxY - 2)] {
                #expect(apart.end(at: point) == end)
            }
        }
        #expect(apart.end(at: CGPoint(x: 380, y: 300)) == nil && apart.end(at: CGPoint(x: apart.start.midX, y: 50)) == nil)
    }

    /// One inside the other, or exactly on top of it: both can still be taken.
    @Test func boxesOnTopOfEachOther() {
        for path in [CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1)), CropPath(start: KeyCrop(cx: 0.5, cy: 0.5, s: 1), end: KeyCrop(cx: 0.5, cy: 0.45, s: 0.5))] {
            let same = boxes(Framing(path: path))
            #expect(abs(same.startGrip.y - same.endGrip.y) >= 38)
            #expect(same.end(at: same.startGrip) == .start && same.end(at: same.endGrip) == .end)
        }
        let far = boxes(own)
        #expect(far.startGrip == CGPoint(x: far.start.midX, y: far.start.midY) && far.endGrip == CGPoint(x: far.end.midX, y: far.end.midY))
    }

    // MARK: Everything else that is done to a Shot

    @Test func splittingAndJoining() {
        let moving = list.withFraming(own, in: .movement, at: 0), split = moving.split(at: 70)
        // Both go the whole way in their own time. Joined again they are as before.
        #expect(split[0].framing == own && split[1].framing == own && split[0].mode == .movement && split[1].mode == .movement)
        #expect(isClose(split[1].crop(at: 70, with: formula), split[1].ends(with: formula).start))
        #expect(split.joinedWithNext(0) == moving)
        // The first of the two decides, whether it is the one that moves or the other.
        #expect(moving.joinedWithNext(0)[0].framing == own && moving.joinedWithNext(0)[0].count == 155)
        #expect(moving.joinedWithPrevious(1) == moving.joinedWithNext(0))
        let second = list.withFraming(own, in: .movement, at: 1).joinedWithNext(0)
        #expect(second[0].mode == .manual && second[0].framing == .centred)
    }

    @Test func amongOthers() {
        let moving = list.withFraming(own, in: .movement, at: 0)
        // Others get both ends and go that way in their own time. For the short one it is less.
        let result = moving.like(0, for: [150 ..< 155, 155 ..< 400])
        #expect([1, 2].allSatisfy { result[$0].mode == .movement && result[$0].framing == own })
        #expect(result[1].movementLimit(with: formula) == .tooShort && result[2].movementLimit(with: formula) == nil)
        // Whoever has chosen a Movement has changed the Shot, so "All Shots" leaves it alone.
        #expect(moving.allDragged(x: 0.1, y: 0, with: formula)[0] == moving[0] && moving.allZoomed(to: 2)[0] == moving[0])
        // Back to the centre, and the Movement waits in its Mode.
        let centred = moving.centred(0)
        #expect(centred[0].mode == .manual && centred[0].framing == .centred && centred.withMovement(at: 0, with: formula)[0].framing == own)
    }
}
