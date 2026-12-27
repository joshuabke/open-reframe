// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Moving in the overview, by fingers or by VoiceOver: the Crops of all Shots or of the picked ones, right in their pictures or
/// in the whole picture of one of them. Which ones it is about is in `Overview`.
@MainActor @Observable
final class Moving {
    /// Where the pictures are, for the fingers. Those of all Shots come here, also one that wants to go on with a search that
    /// has stopped, by a tap on its tile.
    @ObservationIgnored var places = PicturePlaces()
    /// The part of the list that is seen, and the heading that covers its upper end.
    @ObservationIgnored var seen: (top: CGFloat, height: CGFloat) = (0, 0)
    @ObservationIgnored var heading: CGFloat = 0
    /// How high a tile is, with what stands below its picture.
    @ObservationIgnored var tile: CGFloat = 0

    private struct Start {
        /// Which Shot the fingers came down on.
        let frame: Int
        /// The one that follows them. There is none if all are to move and every Shot was changed by hand.
        let crop: Crop?
        /// Nil for all.
        let picked: Set<Int>?
        let shots: ShotList
        let isOnList: Bool
        let isOnPicture: Bool
    }

    /// What the fingers began with.
    @ObservationIgnored private var start: Start?
    @ObservationIgnored private var hasMoved = false
    /// Something else was done while the finger was down. What it still does counts for nothing until it is lifted.
    @ObservationIgnored private var isDropped = false
    private unowned let project: OpenProject
    private unowned let overview: Overview

    init(_ project: OpenProject, _ overview: Overview) { (self.project, self.overview) = (project, overview) }

    private var shots: ShotList { project.project.shots }
    private var formula: CropFormula { project.project.formula }
    /// Nil for all.
    private var picked: Set<Int>? { overview.kind == .all ? nil : overview.picked }

    /// The Shot that stands for all that move.
    private var leader: Shot? {
        guard let picked else { return shots.leader(seenAt: shots.range.lowerBound) }
        return overview.kind == .single ? overview.shown.map { shots[$0] } : shots.first { picked.contains($0.start) }
    }

    // MARK: Fingers

    /// Whether a finger at this point of the list is for the pictures. If not, it is for what lies below.
    func takes(_ point: CGPoint) -> Bool {
        guard overview.kind != .all, !isDown else { return true }
        // Below the heading of the Group, which stays at the top, pictures go on.
        guard point.y >= seen.top + heading, let shot = places.shot(at: point, in: shots) else { return false }
        return overview.picked.contains(shot)
    }

    var isDown: Bool { start != nil }

    /// The first finger comes down.
    /// - Parameter point: in the list, if it is there.
    func begin(at point: CGPoint? = nil) {
        dropDragging()
        let shot = point.flatMap { places.shot(at: $0, in: shots) }
        let first = picked == nil ? shots.leader(seenAt: shot ?? shots.range.lowerBound) : shot.flatMap { shots.index(at: $0) }.map { shots[$0] } ?? leader
        start = Start(
            frame: shot ?? first?.start ?? shots.range.lowerBound, crop: first?.cropOfPicture(with: formula), picked: picked, shots: shots,
            isOnList: point != nil, isOnPicture: shot != nil
        )
        isDropped = false
    }

    /// The finger wants to scroll the list.
    func leavesToList(_ way: Fingers.Way) -> Bool {
        guard let start, start.isOnPicture, let crop = start.crop else { return abs(way.y) > abs(way.x) }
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
        if !hasMoved, start.isOnPicture, start.picked != nil { overview.moves(at: start.frame) }
        hasMoved = true
        #if DEBUG
        TestHooks.count("steps")
        #endif
        let (x, y, formula) = (way.x / size.width, way.y / size.height, formula)
        // In a tile the picture follows the finger, in the whole picture the frame does.
        let shift = start.isOnList ? crop.shift(draggingPictureX: x, y: y) : (x: x, y: y)
        project.gesture { shots in
            guard let picked = start.picked else {
                return shots.allDragged(x: shift.x, y: shift.y, with: formula).allPinched(by: way.scale, seenAt: start.frame)
            }
            return shots.each(picked) { $0.dragged($1, x: shift.x, y: shift.y, with: formula).pinched($1, by: way.scale) }
        }
    }

    /// - Parameter point: in the list.
    func tapped(at point: CGPoint) {
        if project.searchProblem != nil, places.isSearch(at: point) { return project.tryAgain() }
        if let shot = places.shot(at: point, in: shots) { overview.tap(shot) }
    }

    /// All fingers are lifted.
    func endDragging() {
        finishDragging()
        isDropped = false
        overview.catchUp()
    }

    /// Before anything else is done: the finger that is still down must not go on with the Shots from before.
    func dropDragging() {
        guard start != nil else { return }
        finishDragging()
        isDropped = true
    }

    private func finishDragging() {
        guard let start else { return }
        self.start = nil
        guard hasMoved else { return }
        hasMoved = false
        if project.endGesture() { overview.made(.moved(shots.countChanged(since: start.shots))) }
        #if DEBUG
        TestHooks.saveCounts()
        #endif
    }

    // MARK: Without fingers

    /// Of one Shot in the list, for VoiceOver.
    func at(_ shot: Int) -> Moving {
        overview.moves(at: shot)
        return self
    }

    var zoom: Double { leader?.framing.zoom ?? 1 }

    func move(x: Double, y: Double) {
        let formula = formula
        change({ $0.allDragged(x: x, y: y, with: formula) }, { $0.dragged($1, x: x, y: y, with: formula) })
    }

    /// All get one Zoom Factor. Picked ones keep how much they differ.
    func zoom(by step: Double) {
        let zoom = min(max(self.zoom + step, 1), Framing.highestZoom), scale = zoom / self.zoom
        change({ $0.allZoomed(to: zoom) }, { $0.pinched($1, by: scale) })
    }

    func resetZoom() {
        guard abs(zoom - 1) > 0.001 else { return }
        change({ $0.allZoomed(to: 1) }, { $0.zoomed($1, to: 1) })
        project.notice.say("Zoom zurückgesetzt")
    }

    private func change(_ all: @escaping (ShotList) -> ShotList, _ one: @escaping (ShotList, Int) -> ShotList) {
        let edit = { [picked] (shots: ShotList) in picked.map { shots.each($0, one) } ?? all(shots) }
        overview.change(.moved(edit(shots).countChanged(since: shots)), edit)
    }

    // MARK: The list

    /// The first Shot whose whole picture is seen, and how far below the top. None at the beginning of the list, where new
    /// Shots may push the others down.
    var anchor: (shot: Int, place: CGFloat)? {
        let top = seen.top + heading, bottom = seen.top + seen.height
        guard seen.top > 1, top < bottom, let shot = places.first(in: top ... bottom), let place = places.place(of: shot) else { return nil }
        return (shot, place.minY - seen.top)
    }

    /// So that a tile comes to this place below the top. A list aligns a point of the tile with the same point of itself.
    /// That point is above both if the tile is higher than the list, as in large text.
    func anchor(at place: CGFloat) -> UnitPoint {
        let rest = seen.height - tile
        return UnitPoint(x: 0, y: abs(rest) < 1 ? 0 : place / rest)
    }

    /// Whether the heading and all pictures of a Group are seen.
    func isSeen(_ group: ShotGroup) -> Bool {
        group.shots.allSatisfy { shot in
            guard let place = places.place(of: shot) else { return false }
            return place.minY - heading >= seen.top && place.maxY <= seen.top + seen.height
        }
    }
}
