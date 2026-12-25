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

private func change(_ cells: [Int] = [], shift: Double = 0, isLost: Bool = false) -> PictureChange {
    PictureChange(columns: 32, rows: 18, moved: cells, shift: (shift, 0), travel: abs(shift), isLost: isLost)
}

/// Three pictures a second at 24 frames per second, so every eighth frame.
private func search(
    _ count: Int = 10, source: Double = 16.0 / 9, target: Double = 9.0 / 16, _ sighting: (Int) -> Sighting
) -> CropChoice.Result? {
    let sightings = (0 ..< count).map { index in
        var sighting = sighting(index)
        sighting.frame = 8 * index
        if index > 0, sighting.change == nil { sighting.change = change() }
        return sighting
    }
    let formula = CropFormula(sourceRatio: source, targetRatio: target, rate: FrameRate(24))
    return CropChoice(formula: formula, sourceRatio: source, count: 8 * (count - 1) + 1, sightings: sightings).result()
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
        return Track.follow(sightings, sourceRatio: 16.0 / 9).map { $0.seen.map { ($0.head.core.x.middle * 1000).rounded() / 1000 } }.sorted { $0[0] < $1[0] }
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

    @Test func movementIsTheLastResort() {
        let cells = [6, 7, 38, 39, 70, 71]
        let result = choice { index in Sighting(frame: 0, change: index > 0 ? change(cells) : nil) }
        #expect(holds(result.crop, 7.0 / 32, width: 2.0 / 32) && result.confidence > Suggestion.unsureBelow && result.confidence < 0.75)
        // All over the picture.
        #expect(search { index in Sighting(frame: 0, change: index > 0 ? change(Array(stride(from: 0, to: 576, by: 5))) : nil) } == nil)
        // Behind a fast camera nothing is clear.
        #expect(search { index in Sighting(frame: 0, change: index > 0 ? change(cells, shift: 0.1) : nil) } == nil)
        #expect(search { index in Sighting(frame: 0, change: index > 0 ? change(cells, isLost: true) : nil) } == nil)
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
}
