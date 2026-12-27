// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Moving in the overview: the Crops of all Shots together, right in their pictures, or one after the other in the whole
/// picture. The Shots themselves are only in `OpenProject`.
@MainActor @Observable
final class Moving {
    enum Kind { case all, one }

    private(set) var kind = Kind.all
    /// The first frame of the Shot that moves alone. Its index may change when Cuts are found.
    private var first: Int
    /// Where the pictures are, for the fingers. All of them come here, also one that wants to go on with a search that has
    /// stopped, by a tap on its tile.
    @ObservationIgnored var places = PicturePlaces()

    /// What the fingers began with: the frame that says which Shot, and the Crop that follows them. There is none if all
    /// are to move and every Shot was changed by hand.
    @ObservationIgnored private var start: (frame: Int, crop: Crop?)?
    @ObservationIgnored private var isOnPicture = false
    @ObservationIgnored private var hasMoved = false
    /// Something else was done while the finger was down. What it still does counts for nothing until it is lifted.
    @ObservationIgnored private var isDropped = false
    private unowned let project: OpenProject

    init(_ project: OpenProject, at first: Int) { (self.project, self.first) = (project, first) }

    private var shots: ShotList { project.project.shots }
    private var formula: CropFormula { project.project.formula }

    /// The index of the Shot that moves alone.
    var picked: Int { shots.index(at: first) ?? 0 }

    func choose(_ kind: Kind) {
        dropDragging()
        self.kind = kind
    }

    func pick(_ index: Int) {
        guard kind == .one, shots.indices.contains(index) else { return }
        dropDragging()
        first = shots[index].start
    }

    // MARK: Fingers

    /// The first finger comes down.
    /// - Parameter point: in the list, if all move.
    func begin(at point: CGPoint? = nil) {
        dropDragging()
        let shot = point.flatMap { places.shot(at: $0, in: shots) }
        let frame = kind == .one ? shots[picked].start : shot ?? shots.range.lowerBound
        let leader = kind == .one ? shots[picked] : shots.leader(seenAt: frame)
        (start, isOnPicture, isDropped) = ((frame, leader?.cropOfPicture(with: formula)), shot != nil, false)
    }

    /// The finger wants to scroll the list.
    func leavesToList(_ way: Fingers.Way) -> Bool {
        guard isOnPicture, let crop = start?.crop else { return abs(way.y) > abs(way.x) }
        return crop.leavesToList(draggingPictureX: way.x, y: way.y)
    }

    /// - Parameter way: all of it since the gesture began.
    /// - Parameter size: of a picture on the screen.
    func drag(_ way: Fingers.Way, over size: CGSize) {
        guard !isDropped, let start, size.width > 0, size.height > 0 else { return }
        guard let crop = start.crop else {
            isDropped = true
            return project.notice.say("Du hast jeden Shot einzeln geändert. Mit „Einzeln“ kannst du sie weiter verschieben.")
        }
        hasMoved = true
        #if DEBUG
        TestHooks.count("steps")
        #endif
        let (x, y, formula) = (way.x / size.width, way.y / size.height, formula)
        switch kind {
        case .all:
            let shift = crop.shift(draggingPictureX: x, y: y)
            project.gesture { $0.allDragged(x: shift.x, y: shift.y, with: formula).allPinched(by: way.scale, seenAt: start.frame) }
        case .one:
            project.gesture { shots in
                let index = shots.index(at: start.frame) ?? 0
                return shots.dragged(index, x: x, y: y, with: formula).pinched(index, by: way.scale)
            }
        }
    }

    /// - Parameter point: in the list.
    func tapped(at point: CGPoint) { if project.searchProblem != nil, places.isSearch(at: point) { project.tryAgain() } }

    /// All fingers are lifted.
    func endDragging() {
        finishDragging()
        isDropped = false
    }

    /// Before anything else is done: the finger that is still down must not go on with the Shots from before.
    func dropDragging() {
        guard start != nil else { return }
        finishDragging()
        isDropped = true
    }

    private func finishDragging() {
        start = nil
        guard hasMoved else { return }
        hasMoved = false
        project.endGesture()
        #if DEBUG
        TestHooks.saveCounts()
        #endif
    }

    // MARK: Without fingers

    var zoom: Double { kind == .one ? shots[picked].framing.zoom : shots.zoomOfAll(seenAt: shots.range.lowerBound) ?? 1 }

    func move(x: Double, y: Double) {
        let formula = formula
        change({ $0.allDragged(x: x, y: y, with: formula) }, { $0.dragged($1, x: x, y: y, with: formula) })
    }

    func zoom(by step: Double) { zoom(to: min(max(zoom + step, 1), Framing.highestZoom)) }

    func resetZoom() {
        guard abs(zoom - 1) > 0.001 else { return }
        zoom(to: 1)
        project.notice.say("Zoom zurückgesetzt")
    }

    /// There is something to put back.
    var canReset: Bool { (kind == .all ? shots.allCentred() : shots.centred(picked)) != shots }

    /// What is picked goes back to the centre: all Shots but those that were changed alone, or the one.
    func reset() {
        // For Autoframe a Shot that was moved and put back is as it was, so a run would still set it at its end.
        if kind == .all { project.autoframing.cancel() } else { project.autoframing.stop(for: shots[picked].frames) }
        change({ $0.allCentred() }, { $0.centred($1) })
        project.notice.say(kind == .all ? "Ausschnitte zurückgesetzt" : "Ausschnitt zurückgesetzt")
    }

    private func zoom(to value: Double) { change({ $0.allZoomed(to: value) }, { $0.zoomed($1, to: value) }) }

    private func change(_ all: (ShotList) -> ShotList, _ one: (ShotList, Int) -> ShotList) {
        dropDragging()
        let index = picked
        project.edit { kind == .all ? all($0) : one($0, index) }
    }

    /// Nobody understands a step that changes something out of sight, so the Shot that changed is picked.
    func undo() {
        dropDragging()
        let old = shots
        project.undo()
        if kind == .one, let changed = shots.changedShot(since: old, near: first) { first = shots[changed].start }
    }
}
