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
            let result = first.withSuggestions(news, since: first, asked: [0 ..< 150])
            #expect(result[0].mode == .autoframe && result[0].framing(in: .movement) == first[0].framing)
        }
        // The same for a suggested one that he has switched on.
        let one = Suggestion(shot: 0 ..< 150, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.9, doubts: [], movement: found)
        let on = list.withSuggestions(AutoframeResult(suggestions: [one]), since: list).withMovement(at: 0, with: formula)
        #expect(on[0].framing.path == found)
        #expect(on.withSuggestions(AutoframeResult(withoutSubject: [0 ..< 150]), since: on, asked: [0 ..< 150])[0].framing == on[0].framing)
        var other = one
        other.movement = nil
        #expect(on.withSuggestions(AutoframeResult(suggestions: [other]), since: on, asked: [0 ..< 150])[0].framing(in: .movement)?.path == found)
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

    // MARK: Its time

    /// Shot 0 has 150 frames, 25 a second, and 16 are the fewest a Movement gets.
    private func times(_ list: ShotList, _ index: Int = 0) -> ClosedRange<Int> { list[index].time(with: formula) }

    private func moving(_ first: Int, _ last: Int) -> ShotList {
        list.withFraming(own, in: .movement, at: 0).timed(0, .start, at: first, with: formula).timed(0, .end, at: last, with: formula)
    }

    @Test(arguments: [MovementTiming.Curve.soft, .linear]) func beforeAndAfterItTheCropStandsStill(_ curve: MovementTiming.Curve) {
        let list = moving(30, 120).withCurve(curve, at: 0)
        let (shot, ends) = (list[0], list[0].ends(with: formula)), crops = shot.frames.map { shot.crop(at: $0, with: formula) }
        #expect(times(list) == 30 ... 120 && shot.framing.path == own.path && shot.framing.timing.curve == curve)
        #expect(Set(crops[...30]) == [ends.start] && Set(crops[120...]).count == 1 && isClose(crops[120], ends.end))
        let steps = (31 ... 120).map { crops[$0].cx - crops[$0 - 1].cx }
        #expect(steps.allSatisfy { $0 > 0 } && (steps.max()! - steps.min()! < 1e-12) == (curve == .linear))
    }

    /// The highest speed counts over the new, shorter time, and a linear Movement gets further in it than a soft one.
    @Test func theHighestSpeedInItsTime() {
        let across = { (a: Double, b: Double) in list.withFraming(Framing(path: CropPath(start: KeyCrop(cx: a, cy: 0.5, s: 1), end: KeyCrop(cx: b, cy: 0.5, s: 1))), in: .movement, at: 0) }
        let way = { (list: ShotList) in
            let ends = list[0].ends(with: formula)
            return (ends.end.cx - ends.start.cx) / ends.end.w
        }
        let far = across(0.2, 0.8), short = far.timed(0, .start, at: 50, with: formula).timed(0, .end, at: 100, with: formula), linear = short.withCurve(.linear, at: 0)
        #expect(abs(way(far) - 0.5 * 149 / 25 / 1.875) < 1e-12 && far[0].movementLimit(with: formula) == .tooFast)
        #expect(abs(way(short) - 0.5 * 50 / 25 / 1.875) < 1e-12 && abs(way(linear) - 0.5 * 50 / 25) < 1e-12)
        for list in [far, short, linear, far.withCurve(.linear, at: 0)] {
            for frame in 1 ..< 150 {
                let step = list[0].crop(at: frame, with: formula).cx - list[0].crop(at: frame - 1, with: formula).cx
                #expect(step / formula.w * 25 <= 0.5 + 1e-9)
            }
        }
        // In the whole Shot there was time for this one.
        let near = across(0.4, 0.6)
        #expect(near[0].movementLimit(with: formula) == nil && near.timed(0, .end, at: 40, with: formula)[0].movementLimit(with: formula) == .tooFast)
    }

    @Test func settingAnEnd() {
        let (whole, set) = (list.withFraming(own, in: .movement, at: 0), moving(30, 120))
        let after = { (end: Framing.End, frame: Int) in times(set.timed(0, end, at: frame, with: formula)) }
        #expect(times(whole) == 0 ... 149 && times(set) == 30 ... 120)
        // Behind the other one, or too close to it: that one goes to the edge of the Shot.
        for frame in [106, 120, 130, 134] { #expect(after(.start, frame) == frame ... 149) }
        for frame in [15, 20, 30, 44] { #expect(after(.end, frame) == 0 ... frame) }
        #expect(after(.start, 105) == 105 ... 120 && after(.end, 45) == 30 ... 45)
        // Too close to the edge as well: it stops before it. Outside of the Shot is the edge.
        #expect(after(.start, 149) == 134 ... 149 && after(.end, 0) == 0 ... 15)
        #expect(after(.start, -9) == 0 ... 120 && after(.end, 900) == 30 ... 149)
        // Nothing changes if it is there already, in a short Shot, in another Mode and without a Shot.
        #expect(whole.timed(0, .start, at: 0, with: formula) == whole && whole.timed(0, .end, at: 149, with: formula) == whole)
        #expect(set.timed(0, .start, at: 30, with: formula) == set && set.withCurve(.soft, at: 0) == set)
        let short = list.withFraming(own, in: .movement, at: 1)
        #expect(short.timed(1, .start, at: 152, with: formula) == short && short.timed(1, .end, at: 152, with: formula) == short)
        #expect(list.timed(0, .start, at: 30, with: formula) == list && list.withCurve(.linear, at: 0) == list && list.timed(9, .start, at: 30, with: formula) == list)
    }

    /// A finger on the bar that comes close to a mark goes there.
    @Test func snapping() {
        let rate = FrameRate(25)
        #expect([26, 27, 30, 33, 34].map { (30 ... 120).snapped($0, within: 3, at: rate) } == [26, 30, 30, 30, 34])
        #expect([75, 117, 118, 122, 149].map { (30 ... 120).snapped($0, within: 2.5, at: rate) } == [75, 117, 120, 120, 149])
        #expect((30 ... 40).snapped(36, within: 6, at: rate) == 40 && (30 ... 40).snapped(35, within: 6, at: rate) == 30 && (30 ... 45).snapped(31, within: 0, at: rate) == 31)
        // On the bar of a long Shot it has more than a second to both sides, and still only a quarter of one counts.
        #expect([1493, 1494, 1506, 1507].map { (1500 ... 2900).snapped($0, within: 32, at: rate) } == [1493, 1500, 1500, 1507])
        #expect([1484, 1485].map { (1500 ... 2900).snapped($0, within: 32, at: FrameRate(60)) } == [1484, 1500])
    }

    @Test func eachIsOneStep() {
        var project = Project.sample(length: 400)
        project.finishSearch(cuts: [150, 155])
        var editor = ProjectEditor(project)
        editor.edit { [formula] in $0.withMovement(at: 0, with: formula) }
        var steps = [editor.project.shots]
        editor.edit { [formula] in $0.timed(0, .start, at: 60, with: formula) }
        steps.append(editor.project.shots)
        // Both ends change with this one.
        editor.edit { [formula] in $0.timed(0, .end, at: 40, with: formula) }
        steps.append(editor.project.shots)
        editor.edit { $0.withCurve(.linear, at: 0) }
        steps.append(editor.project.shots)
        editor.edit { $0.reversed(0) }
        #expect(times(steps[1]) == 60 ... 149 && times(steps[2]) == 0 ... 40)
        #expect(editor.project.shots[0].framing.timing == steps[3][0].framing.timing && editor.project.shots != steps[3])
        for shots in steps.reversed() {
            editor.undo()
            #expect(editor.project.shots == shots)
        }
        for shots in steps.dropFirst() {
            editor.redo()
            #expect(editor.project.shots == shots)
        }
    }

    /// Each part goes the whole way in what a Cut leaves of the time, or in all of its Shot if that is too little.
    @Test(arguments: [
        (70, 30 ... 69, 70 ... 120), (20, 0 ... 19, 30 ... 120), (40, 0 ... 39, 40 ... 120), (46, 30 ... 45, 46 ... 120), (110, 30 ... 109, 110 ... 149), (130, 30 ... 120, 130 ... 149),
    ]) func aCutInItsTime(_ cut: Int, _ first: ClosedRange<Int>, _ second: ClosedRange<Int>) {
        let moving = self.moving(30, 120), split = moving.split(at: cut)
        #expect(times(split, 0) == first && times(split, 1) == second)
        for shot in split.prefix(2) {
            let ends = shot.ends(with: formula)
            #expect(isClose(shot.crop(at: shot.start, with: formula), ends.start) && isClose(shot.crop(at: shot.end - 1, with: formula), ends.end))
        }
        #expect(split.joinedWithNext(0) == moving)
        // Whoever sets one end keeps the other where he saw it, whatever is stored from before the Cut.
        if first.count > 16 { #expect(times(split.timed(0, .start, at: first.lowerBound + 1, with: formula)) == first.lowerBound + 1 ... first.upperBound) }
        if second.count > 16 { #expect(times(split.timed(1, .end, at: second.upperBound - 1, with: formula), 1) == second.lowerBound ... second.upperBound - 1) }
    }

    @Test func itsTimeInALongerOrShorterShot() {
        let set = moving(30, 120), whole = list.withFraming(own, in: .movement, at: 0)
        // Its end stays. Without a time of its own it goes on to the new one.
        #expect(times(set.joinedWithNext(0)) == 30 ... 120 && times(whole.joinedWithNext(0)) == 0 ... 154)
        // By another Range.
        #expect(times(set.fitted(to: 50 ..< 400)) == 50 ... 120 && times(set.fitted(to: 0 ..< 100)) == 30 ... 99 && times(set.fitted(to: 125 ..< 400)) == 125 ... 149)
    }

    /// As long as the search is running, the last Shot grows and gets Cuts.
    @Test func itsTimeWhileCutsAreSearched() {
        var project = Project.sample(length: 900)
        project.add(FoundShots(range: 0 ..< 900, cuts: [], settled: 250, done: 300))
        var editor = ProjectEditor(project)
        editor.edit { [formula] in $0.withMovement(at: 0, with: formula) }
        editor.edit { [formula] in $0.timed(0, .start, at: 200, with: formula) }
        #expect(times(editor.project.shots) == 200 ... 299)
        editor.add(FoundShots(range: 0 ..< 900, cuts: [], settled: 550, done: 600))
        #expect(times(editor.project.shots) == 200 ... 599)
        // The last frame there is now is not the last of the Shot, so the end stays there.
        editor.edit { [formula] in $0.timed(0, .end, at: 599, with: formula) }
        editor.add(FoundShots(range: 0 ..< 900, cuts: [], settled: 850, done: 890))
        #expect(times(editor.project.shots) == 200 ... 599)
        editor.undo()
        #expect(times(editor.project.shots) == 200 ... 889)
        editor.redo()
        editor.add(FoundShots(range: 0 ..< 900, cuts: [870], settled: 900, done: 900))
        #expect(times(editor.project.shots) == 200 ... 599 && editor.project.shots.count == 2 && editor.project.shots[1].mode == .manual)
        // A Cut in front of its time leaves nothing of it.
        project.add(FoundShots(range: 0 ..< 900, cuts: [], settled: 250, done: 300))
        editor = ProjectEditor(project)
        editor.edit { [formula] in $0.withMovement(at: 0, with: formula) }
        editor.edit { [formula] in $0.timed(0, .start, at: 280, with: formula) }
        editor.add(FoundShots(range: 0 ..< 900, cuts: [270], settled: 550, done: 600))
        #expect(times(editor.project.shots) == 0 ... 269)
    }

    /// As long after the first frame, as far as there are frames.
    @Test func othersGetItsTime() {
        let start = list.withFraming(own, in: .movement, at: 0).timed(0, .start, at: 30, with: formula).withCurve(.linear, at: 0)
        #expect(times(start.like(0, for: [155 ..< 400], with: formula), 2) == 185 ... 399)
        let both = start.timed(0, .end, at: 120, with: formula), other = both.like(0, for: [155 ..< 400], with: formula)
        #expect(times(other, 2) == 185 ... 275 && other[2].framing.timing.curve == .linear && other[2].framing.path == own.path)
        #expect(isClose(other[2].crop(at: 200, with: formula), both[0].crop(at: 45, with: formula)))
        #expect(times(both.likePrevious(1, with: formula), 1) == 150 ... 154)
        // What counts is what the Shot shows, not what is stored from before a Cut.
        let split = both.split(at: 70)
        #expect(times(split.like(0, for: [155 ..< 400], with: formula), 3) == 185 ... 399 && times(split.like(1, for: [155 ..< 400], with: formula), 3) == 155 ... 205)
    }

    @Test func onlyAMovementHasATime() {
        let set = moving(30, 120), start = list.withMovement(at: 0, with: formula), mine = start.timed(0, .end, at: 80, with: formula)
        #expect(set.withFraming(set[0].framing, in: .manual, at: 0)[0].framing == Framing(path: CropPath(still: own.path.start)))
        // It waits with the ends, and fingers leave it alone.
        #expect(set.withMode(.manual, at: 0).withMovement(at: 0, with: formula) == set)
        #expect(times(set.dragged(0, x: 0.05, y: 0, of: .end, with: formula).zoomed(0, to: 1.4).pinched(0, by: 1.1, of: .start)) == 30 ... 120)
        // What is found is for the whole Shot, and too late for whoever has set a time.
        #expect(times(start.withMovement(found, for: 0 ..< 150, since: start)) == 0 ... 149)
        #expect(mine != start && mine.withMovement(found, for: 0 ..< 150, since: start) == mine)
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
        let result = moving.like(0, for: [150 ..< 155, 155 ..< 400], with: formula)
        #expect([1, 2].allSatisfy { result[$0].mode == .movement && result[$0].framing == own })
        #expect(result[1].movementLimit(with: formula) == .tooShort && result[2].movementLimit(with: formula) == nil)
        // Whoever has chosen a Movement has changed the Shot, so "All Shots" leaves it alone.
        #expect(moving.allDragged(x: 0.1, y: 0, with: formula)[0] == moving[0] && moving.allZoomed(to: 2)[0] == moving[0])
        // Back to the centre, and the Movement waits in its Mode.
        let centred = moving.centred(0)
        #expect(centred[0].mode == .manual && centred[0].framing == .centred && centred.withMovement(at: 0, with: formula)[0].framing == own)
    }
}
