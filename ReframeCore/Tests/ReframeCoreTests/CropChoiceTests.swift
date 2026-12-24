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
private func choice(
    _ count: Int = 10, source: Double = 16.0 / 9, target: Double = 9.0 / 16, _ sighting: (Int) -> Sighting
) -> CropChoice.Result {
    let sightings = (0 ..< count).map { index in
        var sighting = sighting(index)
        sighting.frame = 8 * index
        if index > 0, sighting.change == nil { sighting.change = change() }
        return sighting
    }
    let formula = CropFormula(sourceRatio: source, targetRatio: target, rate: FrameRate(24))
    return CropChoice(formula: formula, sourceRatio: source, count: 8 * (count - 1) + 1, sightings: sightings).result()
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
        let alone = choice { index in Sighting(frame: 0, faces: index == 4 ? [face(0.9)] : []) }
        #expect(alone.crop == KeyCrop(cx: 0.5, cy: 0.5, s: 1) && alone.confidence < 0.2 && alone.doubts == [.seldomSeen])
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
        let result = choice(count) { _ in Sighting(frame: 0) }
        #expect(result.crop == KeyCrop(cx: 0.5, cy: 0.5, s: 1) && result.confidence < 0.2 && result.doubts == [.nothingFound] && result.movement == nil)
    }

    @Test func aShotOfOneFrame() {
        let result = choice(1) { _ in Sighting(frame: 0, faces: [face(0.8)]) }
        #expect(holds(result.crop, 0.8) && result.confidence > 0.9 && result.movement == nil)
    }

    @Test func theSameRatioNeedsNoChoice() {
        #expect(choice(target: 16.0 / 9) { _ in Sighting(frame: 0) } == .init(confidence: 1))
        // Hardly anything is cut off, so there is hardly anything to be wrong about.
        #expect(choice(target: 1.7) { _ in Sighting(frame: 0) }.confidence > 0.8)
    }

    // MARK: What moves

    @Test func movementIsTheLastResort() {
        let cells = [6, 7, 38, 39, 70, 71]
        let result = choice { index in Sighting(frame: 0, change: index > 0 ? change(cells) : nil) }
        #expect(holds(result.crop, 7.0 / 32, width: 2.0 / 32) && result.confidence > Suggestion.unsureBelow && result.confidence < 0.75)
        // All over the picture.
        let spread = choice { index in Sighting(frame: 0, change: index > 0 ? change(Array(stride(from: 0, to: 576, by: 5))) : nil) }
        #expect(spread.crop == KeyCrop(cx: 0.5, cy: 0.5, s: 1) && spread.confidence < 0.2 && spread.doubts == [.nothingFound])
        // Behind a fast camera nothing is certain.
        let fast = choice { index in Sighting(frame: 0, change: index > 0 ? change(cells, shift: 0.1) : nil) }
        #expect(fast.crop == KeyCrop(cx: 0.5, cy: 0.5, s: 1) && fast.confidence < 0.2 && fast.doubts == [.nothingFound, .cameraMoves])
        let lost = choice { index in Sighting(frame: 0, change: index > 0 ? change(isLost: true) : nil) }
        #expect(lost.confidence < 0.2 && lost.doubts.contains(.cameraMoves))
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
