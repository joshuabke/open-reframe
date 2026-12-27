// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import Testing
@testable import ReframeCore

/// A face with this centre and width, about square in a picture of 16:9.
private func face(_ x: Double, _ y: Double = 0.35, width: Double = 0.08, gaze: Double = 0) -> Sighting.Face {
    let height = width * 16 / 9
    return .init(box: Box(x: x - width / 2 ... x + width / 2, y: y - height / 2 ... y + height / 2), gaze: gaze)
}

private func person(_ x: Double, width: Double = 0.2) -> Box { Box(x: x - width / 2 ... x + width / 2, y: 0.2 ... 0.7) }

private func change(_ cells: [Int] = [], strength: Double = 10, shift: Double = 0, isLost: Bool = false) -> PictureChange {
    PictureChange(columns: 32, rows: 18, moved: cells.map { .init(cell: $0, strength: strength) }, shift: (shift, 0), travel: abs(shift), isLost: isLost)
}

/// These columns and rows of it.
private func cells(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> [Int] { rows.flatMap { row in columns.map { 32 * row + $0 } } }

/// Three pictures a second at 24 frames per second, so every eighth frame.
private func search(
    _ count: Int = 10, source: Double = 16.0 / 9, target: Double = 9.0 / 16, _ sighting: (Int) -> Sighting
) -> CropChoice.Result? {
    // It throws only when it is cancelled.
    try? look(count, source: source, target: target, sighting).result()
}

private func look(_ count: Int, source: Double = 16.0 / 9, target: Double = 9.0 / 16, _ sighting: (Int) -> Sighting) -> CropChoice {
    let sightings = (0 ..< count).map { index in
        var sighting = sighting(index)
        sighting.frame = 8 * index
        if index > 0 { sighting.change = sighting.change ?? change() }
        // What moves steadily moved in the last moment as well.
        sighting.quick = sighting.quick ?? sighting.change
        return sighting
    }
    let formula = CropFormula(sourceRatio: source, targetRatio: target, rate: FrameRate(24))
    return CropChoice(formula: formula, sourceRatio: source, count: 8 * (count - 1) + 1, sightings: sightings)
}

/// Where there is a Subject. Without one, nothing about the Confidence is true.
private func choice(
    _ count: Int = 10, source: Double = 16.0 / 9, target: Double = 9.0 / 16, _ sighting: (Int) -> Sighting
) -> CropChoice.Result {
    search(count, source: source, target: target, sighting) ?? .init(confidence: .nan)
}

struct CropChoiceTests {
    /// Width of the largest Crop of 9:16 in 16:9.
    let size = 81.0 / 256

    private func holds(_ crop: KeyCrop, _ x: Double, width: Double = 0.08) -> Bool {
        crop.cx - size / 2 <= x - width / 2 && x + width / 2 <= crop.cx + size / 2
    }

    @Test(arguments: [0.05, 0.2, 0.5, 0.71, 0.95]) func aFaceIsInside(_ x: Double) {
        let result = choice { _ in Sighting(frame: 0, faces: [face(x)]) }
        #expect(holds(result.crop, x) && result.crop.s == 1 && result.crop.cy == 0.5)
        #expect(result.confidence > 0.9 && result.doubts.isEmpty && result.movement == nil)
    }

    @Test func roomWhereTheFaceLooks() {
        let (left, ahead, right) = (-0.7, 0.0, 0.7)
        let centres = [left, ahead, right].map { gaze in choice { _ in Sighting(frame: 0, faces: [face(0.5, gaze: gaze)]) }.crop }
        #expect(centres[0].cx < 0.49 && abs(centres[1].cx - 0.5) < 0.01 && centres[2].cx > 0.51)
        for crop in centres { #expect(holds(crop, 0.5)) }
    }

    @Test func roomAboveTheHead() {
        // An upright film for a wide target: the Crop is as wide as the picture and moves up and down.
        let result = choice(source: 9.0 / 16, target: 16.0 / 9) { _ in
            Sighting(frame: 0, faces: [.init(box: Box(x: 0.4 ... 0.6, y: 0.3 ... 0.4))])
        }
        let half = 81.0 / 512
        #expect(result.crop.cx == 0.5 && result.crop.s == 1 && result.confidence > 0.9)
        #expect(result.crop.cy - half < 0.265 && result.crop.cy > 0.355 && result.crop.cy + half > 0.42)
    }

    @Test(arguments: [0.05, 0.16]) func theBackOfAHeadSeenFromTheSide(_ width: Double) {
        // The hair is where the face does not look. As long as the whole head fits, all of it is inside.
        for gaze in [-0.9, 0.9] {
            let result = choice { _ in Sighting(frame: 0, faces: [face(0.5, width: width, gaze: gaze)]) }
            let back = 0.5 - gaze / 0.9 * 1.2 * width
            #expect(abs(back - result.crop.cx) <= size / 2 + 0.002 && holds(result.crop, 0.5, width: width) && result.confidence > 0.9)
        }
    }

    @Test func cutHairIsNoDoubt() {
        // Two places: the face is always inside, but the hair would need a wider Crop.
        let hair = choice { index in Sighting(frame: 0, faces: [face(index < 5 ? 0.42 : 0.62, width: 0.1, gaze: 0.9)]) }
        #expect(holds(hair.crop, 0.42, width: 0.09) && holds(hair.crop, 0.61, width: 0.09))
        #expect(hair.confidence > 0.9 && hair.doubts.isEmpty)
    }

    @Test(arguments: [0.3, 0.4, 0.6]) func aFaceLargerThanTheCrop(_ width: Double) {
        // Another place would not show more of it, so there is nothing to look at again.
        let close = choice { _ in Sighting(frame: 0, faces: [face(0.5, width: width)]) }
        #expect(abs(close.crop.cx - 0.5) < 0.01 && close.confidence > 0.9 && close.doubts.isEmpty)
        // At the edge of the picture, and it holds its head a little differently in every picture.
        let edge = choice { index in Sighting(frame: 0, faces: [face(0.95 - width / 2 + 0.01 * Double(index % 3), width: width)]) }
        #expect(edge.confidence > 0.9 && edge.doubts.isEmpty)
        // But half of the time it is somewhere else, and only a Movement would help.
        let leaves = choice { index in Sighting(frame: 0, faces: [face(index < 5 ? 0.3 : 0.7, width: width)]) }
        #expect(width > 0.5 || leaves.confidence < Suggestion.unsureBelow && leaves.doubts == [.subjectLeaves])
    }

    @Test func theMainPersonComesFirst() {
        // Together the two on the right are worth more, but nobody else is worth cutting the main person.
        let result = choice { _ in Sighting(frame: 0, faces: [face(0.2, width: 0.1), face(0.7, width: 0.08), face(0.85, width: 0.08)]) }
        #expect(holds(result.crop, 0.2, width: 0.1) && result.doubts == [.onlyOneFits])
    }

    @Test(arguments: [0.24, 0.4]) func somebodyWithoutAFaceCountsToo(_ width: Double) {
        // At the head of this person nobody was recognised, but the Shot shows two of the same size.
        let result = choice { _ in Sighting(frame: 0, faces: [face(0.15, width: 0.1)], people: [person(0.8, width: width)]) }
        #expect(holds(result.crop, 0.15, width: 0.1) && result.confidence < Suggestion.unsureBelow && result.doubts == [.onlyOneFits])
        // He goes after half of the Shot.
        let short = choice { index in Sighting(frame: 0, faces: [face(0.15, width: 0.1)], people: index < 5 ? [person(0.8, width: 0.24)] : []) }
        #expect(short.confidence > 0.8 && short.doubts.isEmpty)
        // People in the background, however many there are.
        let small = choice { _ in Sighting(frame: 0, faces: [face(0.15, width: 0.1)], people: [person(0.5, width: 0.08), person(0.7, width: 0.1), person(0.9, width: 0.1)]) }
        #expect(small.confidence > 0.9 && small.doubts.isEmpty)
        // Half as large as the head in front is not enough for a "?" either.
        let behind = choice { _ in Sighting(frame: 0, faces: [face(0.15, width: 0.1)], people: [person(0.8, width: 0.17)]) }
        #expect(behind.confidence > Suggestion.unsureBelow)
        // Neither is a tenth narrower, because the shoulders tell the size of a head only roughly.
        let rough = choice { _ in Sighting(frame: 0, faces: [face(0.15, width: 0.1)], people: [person(0.8, width: 0.21)]) }
        #expect(rough.confidence > Suggestion.unsureBelow && rough.doubts == [.onlyOneFits])
        // Next to the face, inside the same Crop, he is no rival.
        let beside = choice { _ in Sighting(frame: 0, faces: [face(0.5, width: 0.06)], people: [person(0.6, width: 0.1)]) }
        #expect(beside.confidence > 0.9 && beside.doubts.isEmpty)
    }

    @Test func aFastCameraMakesPeopleLessCertain() {
        let picture = { (index: Int, people: Bool) in
            let x = 0.6 - 0.05 * Double(index)
            return Sighting(frame: 0, faces: people ? [] : [face(x)], people: people ? [person(x)] : [], change: index > 0 ? change(shift: 0.05) : nil)
        }
        let people = choice(4) { picture($0, true) }
        #expect(people.doubts == [.cameraMoves] && people.confidence < Suggestion.unsureBelow)
        #expect(choice(4) { picture($0, false) }.doubts.isEmpty)
    }

    // MARK: Who is who

    @Test func walkingIsStillTheSamePerson() {
        // Small and at the usual pace: two heads further in every picture.
        for camera in [0.0, 0.05] {
            let result = choice(5) { index in
                Sighting(frame: 0, faces: [face(0.10 + 0.06 * Double(index), width: 0.02)], change: index > 0 ? change(shift: camera) : nil)
            }
            #expect(holds(result.crop, 0.10, width: 0.02) && holds(result.crop, 0.34, width: 0.02))
            #expect(result.confidence > 0.9 && result.doubts.isEmpty)
        }
    }

    @Test func aPanPastSomebody() {
        // He stands still, the camera does not: five heads further in every picture.
        let result = choice(5) { index in
            Sighting(frame: 0, faces: [face(0.80 - 0.05 * Double(index), width: 0.01)], change: index > 0 ? change(shift: 0.05) : nil)
        }
        #expect(holds(result.crop, 0.80, width: 0.01) && holds(result.crop, 0.60, width: 0.01) && result.confidence > 0.9)
    }

    private func tracks(_ pictures: [[Double]], width: Double = 0.02) -> [[Double]] {
        let sightings = pictures.enumerated().map { index, places in
            Sighting(frame: 8 * index, faces: places.map { face($0, width: width) }, change: index > 0 ? change() : nil)
        }
        return try! Track.follow(sightings, sourceRatio: 16.0 / 9).map { $0.seen.map { ($0.head.core.x.middle * 1000).rounded() / 1000 } }.sorted { $0[0] < $1[0] }
    }

    @Test func twoPeopleStayTwo() {
        // They stand next to each other, and one or the other is not seen now and then.
        let near: [[Double]] = [[0.50, 0.55], [0.50, 0.55], [0.55], [0.50], [0.55], [0.50, 0.55]]
        #expect(tracks(near) == [[0.5, 0.5, 0.5, 0.5], [0.55, 0.55, 0.55, 0.55, 0.55]])
        // They walk side by side, each to where the other one was.
        let ways: [[Double]] = [[0.1, 0.15, 0.2, 0.25, 0.3], [0.15, 0.2, 0.25, 0.3, 0.35]]
        #expect(tracks((0 ..< 5).map { [ways[0][$0], ways[1][$0]] }) == ways)
        // They cross. In the middle only one is seen.
        let right: [Double] = [0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6]
        let left: [Double] = right.reversed()
        let found = tracks([[left[0], right[0]], [left[1], right[1]], [left[2], right[2]], [right[3]], [left[4], right[4]], [left[5], right[5]], [left[6], right[6]]])
        #expect(found.map { [$0[0], $0[$0.count - 1]] } == [[0.3, 0.6], [0.6, 0.3]])
    }

    @Test func nobodyIsExpectedForEver() {
        // Four seconds behind something, and then five and a bit.
        #expect(tracks((0 ..< 14).map { $0 == 0 || $0 == 13 ? [0.5] : [] }) == [[0.5, 0.5]])
        #expect(tracks((0 ..< 18).map { $0 == 0 || $0 == 17 ? [0.5] : [] }) == [[0.5], [0.5]])
        // Somebody who was there for longer is.
        #expect(tracks((0 ..< 28).map { $0 < 5 || $0 == 24 ? [0.5] : [] }).count == 1)
        // Back in the same place he is inside again, as if he had been followed.
        let result = choice(80) { index in Sighting(frame: 0, faces: index % 40 < 20 ? [] : [face(0.2)]) }
        let always = choice(80) { index in Sighting(frame: 0, faces: index % 2 == 0 ? [] : [face(0.2)]) }
        #expect(holds(result.crop, 0.2) && abs(result.confidence - always.confidence) < 0.01)
    }

    /// Three pictures a second. The main person is on the right and is not seen for a while.
    @Test(arguments: [(120, 50 ..< 68, 0.05), (180, 60 ..< 122, 0.045)]) func awayForAWhile(_ count: Int, _ gone: Range<Int>, _ width: Double) {
        let smaller = choice(count) { Sighting(frame: 0, faces: [face(0.2, width: width)] + (gone.contains($0) ? [] : [face(0.8, width: 0.07)])) }
        #expect(smaller.confidence < Suggestion.unsureBelow && smaller.doubts.contains(.onlyOneFits))
        #expect(gone.count > 20 || holds(smaller.crop, 0.8, width: 0.07))
        // Two of the same size, with a face or without. The one who stays is not the only one.
        for hasFace in [true, false] {
            let equal = choice(count) { index in
                let both = [0.1, 0.9].filter { $0 < 0.5 || !(50 ..< 68).contains(index) }.map { somebody($0, 0.08, hasFace: hasFace) }
                return Sighting(frame: 0, faces: both.flatMap(\.faces), people: both.flatMap(\.people))
            }
            #expect(equal.confidence < Suggestion.unsureBelow && equal.doubts == [.onlyOneFits])
        }
    }

    @Test func itStopsWhenItIsCancelled() async {
        let sightings = (0 ..< 3).map { Sighting(frame: 8 * $0, faces: [face(0.2)]) }
        let choice = CropChoice(formula: CropFormula(sourceRatio: 2, targetRatio: 1, rate: FrameRate(24)), sourceRatio: 2, count: 17, sightings: sightings)
        for step in [{ _ = try choice.result() }, { _ = try Track.follow(sightings, sourceRatio: 2) }] as [@Sendable () throws -> Void] {
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                try step()
            }
            await #expect(throws: CancellationError.self) { try await task.value }
        }
    }

    @Test func twoPeopleWhoFitTogether() {
        let result = choice { _ in Sighting(frame: 0, faces: [face(0.35), face(0.52, width: 0.06)]) }
        #expect(holds(result.crop, 0.35) && holds(result.crop, 0.52, width: 0.06))
        #expect(result.confidence > 0.9)
    }

    @Test func twoPeopleAtTheEdges() {
        // The larger one, whole. Not a Crop in between that cuts both.
        let result = choice { _ in Sighting(frame: 0, faces: [face(0.1), face(0.9, width: 0.09)]) }
        #expect(holds(result.crop, 0.9, width: 0.09))
        #expect(result.confidence < Suggestion.unsureBelow && result.doubts.first == .onlyOneFits)
        // Somebody small far behind is no rival.
        let clear = choice { _ in Sighting(frame: 0, faces: [face(0.1, width: 0.12), face(0.9, width: 0.02)]) }
        #expect(holds(clear.crop, 0.1, width: 0.12) && clear.confidence > 0.8)
    }

    @Test func aLittleSmallerDecidesNothing() {
        // The second face gets narrower and narrower, from as wide as the first one to a third of it.
        let sure = stride(from: 1.0, through: 0.33, by: -0.01).map { share in
            choice { _ in Sighting(frame: 0, faces: [face(0.15, width: 0.1), face(0.85, width: 0.1 * share)]) }.confidence
        }
        #expect(sure[0] < 0.4 && sure[15] < Suggestion.unsureBelow && sure.last! > 0.9)
        for (one, next) in zip(sure, sure.dropFirst()) { #expect(next >= one - 1e-9 && next - one < 0.03) }
    }

    @Test func lastingBeforeShort() {
        let result = choice(12) { index in Sighting(frame: 0, faces: [face(0.2)] + (index < 4 ? [face(0.85, width: 0.09)] : [])) }
        #expect(holds(result.crop, 0.2))
    }

    @Test func aFaceInOneOfTenPictures() {
        // As good as nobody.
        #expect(search { index in Sighting(frame: 0, faces: index == 4 ? [face(0.9)] : []) } == nil)
        // Somebody who is there for a third of the Shot is a Subject, but it is worth a look.
        let third = choice(12) { index in Sighting(frame: 0, faces: index < 4 ? [face(0.9)] : []) }
        #expect(holds(third.crop, 0.9) && third.confidence < Suggestion.unsureBelow && third.doubts == [.seldomSeen])
        // And it does not win against somebody who is there all the time.
        let beside = choice { index in Sighting(frame: 0, faces: index == 4 ? [face(0.9, width: 0.2)] : [], people: [person(0.25)]) }
        #expect(holds(beside.crop, 0.25) && beside.confidence > Suggestion.unsureBelow)
    }

    @Test func aFifthOfThePicturesIsEnough() {
        // Too far apart to be followed.
        #expect(search(12) { index in Sighting(frame: 0, faces: index == 3 || index == 4 ? [face(index == 3 ? 0.1 : 0.9)] : []) } == nil)
        let result = search(10) { index in Sighting(frame: 0, faces: index == 3 || index == 4 ? [face(index == 3 ? 0.1 : 0.9)] : []) }
        #expect(result?.confidence ?? 1 < Suggestion.unsureBelow)
        #expect(search(5) { index in Sighting(frame: 0, faces: index == 3 ? [face(0.9)] : []) }?.confidence ?? 1 < Suggestion.unsureBelow)
    }

    /// Somebody with a head this wide, seen from the front or only by the shoulders.
    private func somebody(_ x: Double, _ width: Double, hasFace: Bool) -> Sighting {
        Sighting(frame: 0, faces: hasFace ? [face(x, width: width)] : [], people: hasFace ? [] : [person(x, width: width / 0.55)])
    }

    @Test(arguments: [true, false], [0.07, 0.16]) func runningThroughThePicture(_ hasFace: Bool, _ step: Double) throws {
        // Three and a half heads further in every picture, or eight. Nobody knows that it is the same head.
        let count = step < 0.1 ? 12 : 6
        let result = try #require(search(count) { somebody(0.1 + step * Double($0), 0.02, hasFace: hasFace) })
        #expect(result.confidence < Suggestion.unsureBelow && result.doubts.first == .subjectLeaves)
        // Somebody small who stands behind does not hide him.
        let front = try #require(search(count) { index in
            var sighting = somebody(0.1 + step * Double(index), 0.02, hasFace: hasFace)
            sighting.faces.append(face(0.93, width: 0.006))
            return sighting
        })
        #expect(front.confidence < Suggestion.unsureBelow && (!hasFace || front.crop == result.crop))
    }

    @Test(arguments: [true, false]) func standingAndThenRunningOut(_ hasFace: Bool) throws {
        let result = choice(12) { somebody(0.2 + 0.09 * Double(max(0, $0 - 5)), 0.02, hasFace: hasFace) }
        #expect(holds(result.crop, 0.2, width: 0.02) && result.confidence < Suggestion.unsureBelow && result.doubts.first == .subjectLeaves)
        #expect(!result.doubts.contains(.onlyOneFits), "it is the same one")
        // The same if he stands still again somewhere else.
        let twice = choice(12) { somebody($0 < 6 ? 0.2 : 0.8, 0.02, hasFace: hasFace) }
        #expect(twice.confidence < Suggestion.unsureBelow && twice.doubts == [.subjectLeaves, .seldomSeen])
        // He is gone after three quarters. The last quarter counts, although most of the time he was inside.
        let late = choice(12) { somebody(0.2 + 0.12 * Double(max(0, $0 - 8)), 0.02, hasFace: hasFace) }
        #expect(late.doubts.contains(.subjectLeaves))
        // Running about inside the Crop is no reason to look again, and neither is somebody small far behind.
        let inside = choice(12) { somebody($0 < 6 ? 0.2 : $0 % 2 == 0 ? 0.13 : 0.27, 0.02, hasFace: hasFace) }
        #expect(holds(inside.crop, 0.2, width: 0.02) && inside.confidence > (hasFace ? 0.9 : 0.7) && inside.doubts.isEmpty)
        // Now and then he is seen outside, but most of the time inside, in eight places that have nothing to do with each other.
        let about = choice(20) { index in
            let place = index - 10
            return Sighting(frame: 0, faces: [index < 10 ? face(0.5, 0.5, width: 0.02) : place < 8 ? face(0.4 + 0.2 * Double(place % 2), 0.1 + 0.2 * Double(place / 2), width: 0.02) : face(place == 8 ? 0.05 : 0.95, width: 0.02)])
        }
        #expect(about.confidence > 0.6 && about.doubts == [.subjectLeaves])
        let behind = choice(12) { $0 < 9 ? somebody(0.2, 0.05, hasFace: hasFace) : somebody(0.9, 0.02, hasFace: hasFace) }
        #expect(!behind.doubts.contains(.subjectLeaves))
    }

    @Test func aFewSmallFacesAreNotTheSubject() {
        // Vision sees a face here and there. Somebody is there all the time, but does not turn round.
        let result = choice(12) { Sighting(frame: 0, faces: $0 % 3 == 0 ? [face(0.5 + 0.04 * Double($0), width: 0.02)] : [], people: [person(0.2)]) }
        #expect(holds(result.crop, 0.2) && result.confidence > Suggestion.unsureBelow)
    }

    @Test func aPersonWhoTurnsAwayIsStillTheSame() {
        let result = choice { index in Sighting(frame: 0, faces: index < 5 ? [face(0.7)] : [], people: [person(0.7)]) }
        #expect(holds(result.crop, 0.7) && result.confidence > 0.9)
    }

    @Test func peopleWithoutAFace() {
        let result = choice { _ in Sighting(frame: 0, people: [person(0.25)]) }
        #expect(holds(result.crop, 0.25) && result.confidence > Suggestion.unsureBelow && result.confidence < 0.8)
    }

    @Test func facesBeforePeopleBeforeMovement() {
        let cells = [30, 31, 62, 63]
        let result = choice { index in Sighting(frame: 0, faces: [face(0.2)], people: [person(0.8, width: 0.3)], change: index > 0 ? change(cells) : nil) }
        #expect(holds(result.crop, 0.2))
        let people = choice { index in Sighting(frame: 0, people: [person(0.2)], change: index > 0 ? change(cells) : nil) }
        #expect(holds(people.crop, 0.2))
    }

    @Test(arguments: [1, 2, 3, 40]) func nothingToSee(_ count: Int) {
        #expect(search(count) { _ in Sighting(frame: 0) } == nil)
    }

    @Test func aShotOfOneFrame() {
        let result = choice(1) { _ in Sighting(frame: 0, faces: [face(0.8)]) }
        #expect(holds(result.crop, 0.8) && result.confidence > 0.9 && result.movement == nil)
    }

    @Test func theSameRatioNeedsNoChoice() {
        #expect(choice(target: 16.0 / 9) { _ in Sighting(frame: 0) } == .init(confidence: 1))
        // Hardly anything is cut off, so there is hardly anything to be wrong about.
        let twoAtTheEdges = { (_: Int) in Sighting(frame: 0, faces: [face(0.02, width: 0.04), face(0.98, width: 0.04)]) }
        #expect(choice(target: 1.7, twoAtTheEdges).confidence > 0.8 && choice(target: 1, twoAtTheEdges).confidence < Suggestion.unsureBelow)
    }

    // MARK: What moves

    private func moving(_ count: Int = 10, quick: PictureChange? = nil, _ change: (Int) -> PictureChange) -> CropChoice.Result? {
        search(count) { index in index > 0 ? Sighting(frame: 0, change: change(index), quick: quick) : Sighting(frame: 0) }
    }

    @Test func somethingThatMoves() throws {
        let place = cells(6 ... 7, 0 ... 2)
        let result = try #require(moving { _ in change(place) })
        #expect(holds(result.crop, 7.0 / 32, width: 2.0 / 32) && result.confidence > Suggestion.unsureBelow && result.doubts.isEmpty)
        // It is the same with a camera that moves, as long as that can be told from what moves in front of it.
        #expect(moving { _ in change(place, shift: 0.1) }?.crop == result.crop)
        #expect(moving { _ in change(place, isLost: true) } == nil)
        // A speck is nothing, and a face comes first.
        #expect(moving { _ in change([40, 41]) } == nil)
        #expect(holds(choice { index in Sighting(frame: 0, faces: [face(0.8)], change: index > 0 ? change(place) : nil) }.crop, 0.8))
    }

    /// A body that sways slowly at the right edge, and hands that are smaller but much faster.
    @Test func whatIsFastCountsMore() throws {
        let body = cells(21 ... 31, 0 ... 17), hands = cells(9 ... 16, 8 ... 12)
        let result = try #require(moving(quick: change(hands)) { _ in change(body + hands) })
        #expect(holds(result.crop, 13.0 / 32, width: 8.0 / 32) && result.confidence > Suggestion.unsureBelow)
        // Alone it is what moves.
        let alone = try #require(moving(quick: change()) { _ in change(body) })
        #expect(alone.crop.cx > 0.8)
    }

    /// The Crop is ten cells wide.
    @Test func widerThanTheCrop() throws {
        // Two hands far apart on the keys, with more going on at the left one.
        let wide = try #require(moving { _ in change(cells(6 ... 21, 8 ... 10) + cells(8 ... 13, 11 ... 13)) })
        #expect((0.25 ... 0.4).contains(wide.crop.cx) && wide.confidence > Suggestion.unsureBelow, "\(wide)")
        // All over the picture: the middle, but somebody should have a look.
        let all = try #require(moving { _ in change(cells(0 ... 31, 0 ... 17)) })
        #expect(abs(all.crop.cx - 0.5) < 0.01 && all.confidence < Suggestion.unsureBelow && all.doubts.first == .onlyOneFits)
    }

    @Test func movementThatIsUnsure() throws {
        // At both edges at once.
        let two = try #require(moving { _ in change(cells(2 ... 6, 8 ... 10) + cells(25 ... 29, 8 ... 9)) })
        #expect(holds(two.crop, 4.5 / 32, width: 5.0 / 32) && two.confidence < Suggestion.unsureBelow && two.doubts.first == .onlyOneFits)
        // First at the one, then at the other.
        let leaves = try #require(moving { change($0 < 6 ? cells(2 ... 6, 8 ... 10) : cells(25 ... 29, 8 ... 9)) })
        #expect(holds(leaves.crop, 4.5 / 32, width: 5.0 / 32) && leaves.confidence < Suggestion.unsureBelow && leaves.doubts.contains(.subjectLeaves))
        // Once in a long Shot.
        let once = try #require(moving(30) { change($0 == 7 ? cells(2 ... 9, 2 ... 14) : []) })
        #expect(once.confidence < Suggestion.unsureBelow && once.doubts == [.seldomSeen])
        // Most pictures cannot be laid over each other.
        let lost = try #require(moving { $0 % 2 == 0 ? change(cells(2 ... 6, 8 ... 10)) : change(isLost: true) })
        #expect(lost.confidence < Suggestion.unsureBelow && lost.doubts == [.cameraMoves])
    }

    // MARK: Movement possible

    /// Walks from one place to another in so many pictures.
    private func walk(_ count: Int = 15, shift: Double = 0, people: Bool = false) -> CropChoice.Result {
        choice(count) { index in
            let x = 0.2 + 0.6 * Double(index) / Double(count - 1)
            return Sighting(frame: 0, faces: people ? [] : [face(x)], people: people ? [person(x)] : [], change: index > 0 ? change(shift: shift) : nil)
        }
    }

    @Test func somebodyWhoWalksThroughThePicture() throws {
        for people in [false, true] {
            let result = walk(people: people)
            #expect(result.confidence < Suggestion.unsureBelow && result.doubts.first == .subjectLeaves)
            let movement = try #require(result.movement)
            #expect(movement.start.cx < 0.35 && movement.end.cx > 0.65 && movement.start.s == 1 && movement.end.s == 1)
        }
        #expect(walk(4).movement == nil, "too short")
        #expect(walk(shift: 0.02).movement == nil, "the camera moves")
        // There and back: no Movement from one place to another keeps up.
        let back = choice(21) { index in Sighting(frame: 0, faces: [face(0.2 + 0.06 * Double(min(index, 20 - index)))]) }
        #expect(back.movement == nil)
        #expect(choice(15) { _ in Sighting(frame: 0, faces: [face(0.4)]) }.movement == nil)
    }

    /// Two columns of cells that go from one place to another without a person.
    private func things(_ count: Int = 25, shift: Double = 0, faces: [Sighting.Face] = [], _ place: (Double) -> Double = { 0.1 + 0.8 * $0 }) throws -> CropPath? {
        try look(count) { index in
            let column = Int(place((Double(index) - 0.5) / Double(count - 1)) * 32)
            return Sighting(frame: 0, faces: faces, change: index > 0 ? change([5, 6, 7, 8].flatMap { [$0 * 32 + column - 1, $0 * 32 + column] }, shift: shift) : nil)
        }.movement()
    }

    @Test func somethingThatGoesThroughThePicture() throws {
        let path = try #require(try things())
        #expect(path.start.cx < 0.25 && path.end.cx > 0.75 && path.start.s == 1 && path.end.s == 1 && path.start.cy == 0.5)
        let back = try #require(try things { 0.9 - 0.8 * $0 })
        #expect(back.start.cx > 0.75 && back.end.cx < 0.25)
        #expect(try things(6) == nil, "too short")
        #expect(try things(12) == nil, "too fast for the highest speed")
        #expect(try things(shift: 0.02) == nil, "the camera moves")
        #expect(try things { $0 < 0.5 ? 0.1 + 1.6 * $0 : 0.9 - 1.6 * ($0 - 0.5) } == nil, "there and back")
        #expect(try things { _ in 0.5 } == nil)
        // Somebody who stands still in front of it is more important.
        #expect(try things(faces: [face(0.5)]) == nil)
    }
}
