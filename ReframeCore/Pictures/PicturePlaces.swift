// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics

/// Where the pictures of the Shots are in the list that shows them, and the tile of the search behind them. It hears only of
/// those that are laid out, so it also has places from before: of Shots that are gone, and of those that have moved out of
/// sight.
public struct PicturePlaces {
    /// By the first frame of the Shot.
    private var places: [Int: CGRect] = [:]
    /// All pictures have the same.
    public private(set) var size = CGSize.zero
    private var search: CGRect?

    public init() {}

    public mutating func set(_ place: CGRect, of shot: Int) {
        // Two pictures never cover each other. What was there before is gone.
        places = places.filter { !$0.value.intersects(place) }
        if search?.intersects(place) == true { search = nil }
        (places[shot], size) = (place, place.size)
    }

    /// Nil when there is no such tile any more.
    public mutating func setSearch(_ place: CGRect?) { search = place }

    /// Whether the tile of the search is there.
    public func isSearch(at point: CGPoint) -> Bool { search?.contains(point) == true }

    /// Where the picture of this Shot was seen last.
    public func place(of shot: Int) -> CGRect? { places[shot] }

    /// The first Shot from the top whose whole picture lies in this part of the list.
    public func first(in part: ClosedRange<Double>) -> Int? {
        places.filter { part.contains($0.value.minY) && part.contains($0.value.maxY) }.min { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }?.key
    }

    /// The first frame of the Shot whose picture is there. Nil between the pictures.
    public func shot(at point: CGPoint, in shots: ShotList) -> Int? {
        guard let start = places.first(where: { $0.value.contains(point) })?.key, let index = shots.index(at: start) else { return nil }
        return shots[index].start == start ? start : nil
    }
}
