// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

/// Which Shots belong together, and how the user corrects that.
struct ShotGroupsTests {
    let formula = CropFormula(sourceRatio: 16.0 / 9, targetRatio: 9.0 / 16, rate: FrameRate(25))
    /// Ten frames each.
    let list = ShotList(range: 0 ..< 80, cuts: Array(stride(from: 10, to: 80, by: 10)))
    /// One number stands for a look. Two cameras that come again, a third one, and two pictures of their own.
    let looks: [Float] = [0, 5, 0.1, 5.1, 9, 0.2, 5.2, 20]

    private func distances(_ list: ShotList, _ looks: [Float]) -> LookDistances {
        LookDistances(zip(list, looks).map { ShotLook(shot: $0.frames, values: [$1]) })
    }

    @Test func theSameCameraIsOneGroup() {
        #expect(list.groups(distances(list, looks)) == [[0, 20, 50], [10, 30, 60]])
        // Whoever looks like only few of a Group does not belong to it: from the first to the last one it would be too far.
        let steps = ShotList(range: 0 ..< 60, cuts: [10, 20, 30, 40, 50])
        #expect(steps.groups(distances(steps, [0, 0.5, 1, 1.5, 2, 2.5])) == [[0, 10, 20], [30, 40, 50]])
        // Without a look there is no Group, and a Shot that was split has none yet.
        #expect(list.groups(LookDistances()).isEmpty)
        #expect(list.split(at: 5).groups(distances(list, looks)) == [[10, 30, 60], [20, 50]])
    }

    /// The distances grow with the search and are the same as if all had come at once.
    @Test func oneAfterTheOther() {
        var found = LookDistances()
        for (shot, look) in zip(list, looks) {
            found.add([ShotLook(shot: shot.frames, values: [look])])
            found.add([ShotLook(shot: shot.frames, values: [look + 7])])
        }
        #expect(list.groups(found) == [[0, 20, 50], [10, 30, 60]] && found.contains(10 ..< 20) && !found.contains(10 ..< 21))
        #expect(list.similar(to: 0, found).map(\.shot) == [20 ..< 30, 50 ..< 60])
    }

    @Test func moving() {
        let seen = distances(list, looks)
        // Into another one, into a new one and into none.
        #expect(list.regrouped([20], to: .group(of: 30), seen).groups(seen) == [[0, 50], [10, 20, 30, 60]])
        #expect(list.regrouped([40, 70], to: .new, seen).groups(seen) == [[0, 20, 50], [10, 30, 60], [40, 70]])
        #expect(list.regrouped([20], to: .none, seen).groups(seen) == [[0, 50], [10, 30, 60]])
        #expect(list.regrouped([20, 30], to: .new, seen).groups(seen) == [[0, 50], [10, 60], [20, 30]])
        // Where it is already, or into one that is gone.
        #expect(list.regrouped([20], to: .group(of: 0), seen) == list && list.regrouped([20], to: .group(of: 40), seen) == list)
        // The Crop is as before, and nothing counts as changed by hand.
        let moved = list.regrouped([20], to: .group(of: 30), seen)
        #expect(zip(moved, list).allSatisfy { $0.isFramed(like: $1) } && moved != list)
        // "Similar Shots" are the same ones.
        #expect(moved.similar(to: 2, seen).map(\.shot.lowerBound).sorted() == [10, 30, 60] && moved.similar(to: 0, seen).map(\.shot.lowerBound) == [50])
        #expect(moved.zoomed(1, to: 2).similar(to: 2, seen).filter { !$0.isSelected }.map(\.shot.lowerBound) == [10])
    }

    /// Two in a Group, and one goes. It must not take the other one along, although they look alike.
    @Test func whoStaysBehindDoesNotFollow() {
        let pair = ShotList(range: 0 ..< 40, cuts: [10, 20, 30]), seen = distances(pair, [0, 0.1, 9, 9.1])
        #expect(pair.regrouped([10], to: .group(of: 20), seen).groups(seen) == [[10, 20, 30]])
        // One that held the others together.
        let bridge = ShotList(range: 0 ..< 40, cuts: [10, 20, 30]), between = distances(bridge, [0, 0.5, 1, 9])
        #expect(bridge.groups(between) == [[0, 10, 20]])
        #expect(bridge.regrouped([10], to: .none, between).groups(between) == [[0, 20]])
    }

    /// Each look is close to the one before it, so the Groups are only as they are because of all of them.
    @Test func onlyTheTouchedOnesChange() throws {
        var project = Project.sample(length: 80)
        project.finishSearch(cuts: Array(stride(from: 10, to: 80, by: 10)))
        // The last two are pictures of their own.
        let looks: [Float] = [0, 0.5, 1, 1.5, 2, 2.5, 20, 40], seen = distances(project.shots, looks)
        var editor = ProjectEditor(project)
        var steps = [editor.project.shots.groups(seen)]
        #expect(steps == [[[0, 10, 20], [30, 40, 50]]])
        let corrections: [(Set<Int>, GroupTarget, [[Int]])] = [
            ([40], .none, [[0, 10, 20], [30, 50]]),
            ([10], .none, [[0, 20], [30, 50]]),
            ([20], .group(of: 30), [[20, 30, 50]]),
            ([0, 60], .new, [[0, 60], [20, 30, 50]]),
            ([30], .none, [[0, 60], [20, 50]]),
            ([10, 40], .new, [[0, 60], [10, 40], [20, 50]]),
            ([50], .group(of: 0), [[0, 50, 60], [10, 40]]),
        ]
        for (picked, target, groups) in corrections {
            editor.edit { $0.regrouped(picked, to: target, seen) }
            #expect(editor.project.shots.groups(seen) == groups, "\(picked) to \(target)")
            // The same after it was stored and read again.
            #expect(try Project(json: editor.project.json()).shots.groups(seen) == groups)
            steps.append(groups)
        }
        for groups in steps.dropLast().reversed() {
            editor.undo()
            #expect(editor.project.shots.groups(seen) == groups)
        }
        #expect(!editor.canUndo && editor.project == project)
        for groups in steps.dropFirst() {
            editor.redo()
            #expect(editor.project.shots.groups(seen) == groups)
        }
    }

    /// The search goes on behind a correction. What it finds joins by its look, and all others stay where they were.
    @Test func whatIsFoundLaterMovesNobody() {
        var project = Project.sample(length: 100)
        project.add(FoundShots(range: 0 ..< 100, cuts: [10, 20, 30, 40, 50, 60], settled: 70, done: 70))
        var editor = ProjectEditor(project)
        let looks: [Float] = [0, 0.5, 1, 1.5, 2, 2.5]
        // The last one is still open, so nobody has looked at it.
        editor.edit { $0.regrouped([40], to: .none, distances($0, looks)) }
        editor.finishSearch(cuts: [10, 20, 30, 40, 50, 60, 70, 80, 90])
        let seen = distances(editor.project.shots, looks + [2.6, 2.1, 0.9, 30])
        #expect(editor.project.shots.groups(seen) == [[0, 10, 20, 80], [30, 50, 60, 70]])
        editor.edit { $0.regrouped([50], to: .none, seen) }
        #expect(editor.project.shots.groups(seen) == [[0, 10, 20, 80], [30, 60, 70]])
    }

    /// A Shot without a Group is written down as well, but its parts belong together only if they look like it.
    @Test func aSplitShotThatWasAlone() {
        let placed = list.regrouped([20], to: .none, distances(list, looks))
        // The one at 40 has nobody, the one at 10 has two others.
        let split = placed.split(at: 45).split(at: 15)
        #expect(split.groups(LookDistances()) == [[0, 50], [10, 15, 30, 60]])
        let alike = LookDistances([ShotLook(shot: 40 ..< 45, values: [9]), ShotLook(shot: 45 ..< 50, values: [9.1])])
        #expect(split.groups(alike).contains([40, 45]))
    }

    /// Split, joined, and a Cut that the search finds later, also in the steps for undo.
    @Test func itSurvivesOtherCuts() throws {
        var project = Project.sample(length: 80)
        project.add(FoundShots(range: 0 ..< 80, cuts: [10, 20, 30, 40, 50], settled: 60, done: 60))
        var editor = ProjectEditor(project)
        let early = distances(editor.project.shots, [0, 5, 0.1, 5.1])
        #expect(editor.edit { $0.regrouped([20], to: .group(of: 10), early) })
        let key = try #require(editor.project.shots[2].group)
        #expect(editor.project.shots.map(\.group) == [editor.project.shots[0].group, key, key, key, nil, nil] && editor.project.shots[0].group != key)

        editor.edit { $0.split(at: 25) }
        #expect(editor.project.shots[2].group == key && editor.project.shots[3].group == key)
        editor.edit { $0.joinedWithNext(1) }
        #expect(editor.project.shots[1].frames == 10 ..< 25 && editor.project.shots[1].group == key)

        // What is found later belongs to nobody yet, and joins by its look.
        editor.finishSearch(cuts: [10, 20, 30, 40, 50, 70])
        #expect(editor.project.shots.map(\.start) == [0, 10, 25, 30, 40, 50, 70] && editor.project.shots.suffix(3).allSatisfy { $0.group == nil })
        let seen = distances(editor.project.shots, [0, 5, 0.1, 5.1, 9, 20, 5.2])
        #expect(editor.project.shots.groups(seen) == [[10, 25, 30, 70]])
        for _ in 0 ..< 3 { editor.undo() }
        #expect(!editor.canUndo && editor.project.shots.count == 7 && editor.project.shots.allSatisfy { $0.group == nil })
        for _ in 0 ..< 3 { editor.redo() }
        #expect(editor.project.shots.groups(seen) == [[10, 25, 30, 70]])
        #expect(try Project(json: editor.project.json()) == editor.project)
    }

    /// Format 4 without Groups, as it was before.
    @Test func aFileWithoutGroups() throws {
        var project = Project.sample(length: 80)
        project.finishSearch(cuts: [10, 20])
        let old = String(decoding: try project.json(), as: UTF8.self)
        #expect(!old.contains("group"))
        #expect(try Project(json: Data(old.utf8)) == project)
        project.shots = project.shots.regrouped([0, 10], to: .new, LookDistances()).regrouped([20], to: .none, LookDistances())
        #expect(try Project(json: project.json()).shots.map(\.group) == [1, 1, 0])
    }

    /// Autoframe is at work and the user sorts meanwhile: that is no reason to leave the Shot out.
    @Test func aRunDoesNotCareAboutGroups() {
        let path = CropPath(start: KeyCrop(cx: 0.2, cy: 0.5, s: 1), end: KeyCrop(cx: 0.8, cy: 0.5, s: 1))
        let found = AutoframeResult(suggestions: [Suggestion(shot: 0 ..< 10, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.9, doubts: [], movement: nil)])
        #expect(list.regrouped([0, 10], to: .new, LookDistances()).withSuggestions(found, since: list)[0].mode == .autoframe)
        let moving = list.withMovement(at: 0, with: formula)
        #expect(moving.regrouped([0, 10], to: .new, LookDistances()).withMovement(path, for: 0 ..< 10, since: moving)[0].framing.path == path)
        // Nor does undo in the editor go to a Shot where nothing is seen.
        #expect(list.regrouped([20], to: .none, LookDistances()).changedShot(since: list, near: 0) == nil)
    }

    @Test func theirNamesStay() {
        var numbers = GroupNumbers()
        let names = { (groups: [ShotGroup]) in groups.map { $0.letter + $0.shots.description } }
        #expect(names(numbers.number([[0, 20], [10, 30]])) == ["A[0, 20]", "B[10, 30]"])
        // A Shot is found that makes a Group with an early one: it comes last all the same.
        #expect(names(numbers.number([[0, 20], [5, 60], [10, 30, 50]])) == ["A[0, 20]", "B[10, 30, 50]", "C[5, 60]"])
        // The first Shot of A goes to B. Then all of A does, and undo brings it back.
        #expect(names(numbers.number([[0, 10, 30, 50], [5, 60]])) == ["B[0, 10, 30, 50]", "C[5, 60]"])
        #expect(names(numbers.number([[0, 20], [5, 60], [10, 30, 50]])) == ["A[0, 20]", "B[10, 30, 50]", "C[5, 60]"])
        #expect([0, 25, 26, 51, 52, 702].map { ShotGroup(number: $0, shots: []).letter } == ["A", "Z", "AA", "AZ", "BA", "AAA"])
    }

    @Test func aTapPicksTheGroup() {
        let group = [0, 20, 50]
        #expect(list.picked(byTapping: 20, in: group) == [0, 20, 50])
        // What was changed by hand is only picked if it is tapped itself, or if there is nothing else.
        let one = list.zoomed(0, to: 2)
        #expect(one.picked(byTapping: 20, in: group) == [20, 50] && one.picked(byTapping: 0, in: group) == [0, 20, 50])
        let all = list.each([0, 20, 50]) { $0.zoomed($1, to: 2) }
        #expect(all.picked(byTapping: 20, in: group) == [0, 20, 50])
    }

    @Test func severalMoveTogether() {
        let start = list.dragged(2, x: 0.1, y: 0, with: formula)
        let moved = start.each([0, 20, 25]) { $0.dragged($1, x: 0.05, y: 0, with: formula) }
        #expect(abs(moved[0].framing.path.start.cx - 0.55) < 1e-9 && abs(moved[2].framing.path.start.cx - 0.65) < 1e-9)
        #expect(moved.map(\.isChangedByHand) == [true, false, true, false, false, false, false, false] && moved.countChanged(since: start) == 2)
        #expect(moved.each([0, 20]) { $0.centred($1) } == list && moved.split(at: 5).countChanged(since: moved) == 0)
        // The user picked them, so Autoframe sets them although he had changed them before.
        let asked = [0 ..< 10, 20 ..< 30]
        let found = AutoframeResult(suggestions: asked.map { Suggestion(shot: $0, crop: KeyCrop(cx: 0.7, cy: 0.5, s: 1), confidence: 0.9, doubts: [], movement: nil) })
        #expect(moved.withSuggestions(found, since: moved, asked: asked).map(\.mode).prefix(3) == [.autoframe, .manual, .autoframe])
    }
}
