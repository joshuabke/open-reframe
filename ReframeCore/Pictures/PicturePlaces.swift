// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics

/// Where the pictures of the Shots are in the list that shows them. It hears only of those that are laid out, so it also
/// has places from before: of Shots that are gone, and of those that have moved out of sight.
public struct PicturePlaces {
    /// By the first frame of the Shot.
    private var places: [Int: CGRect] = [:]
    /// All pictures have the same.
    public private(set) var size = CGSize.zero

    public init() {}

    public mutating func set(_ place: CGRect, of shot: Int) {
        // Two pictures never cover each other. What was there before is gone.
        places = places.filter { !$0.value.intersects(place) }
        (places[shot], size) = (place, place.size)
    }

    /// The first frame of the Shot whose picture is there. Nil between the pictures.
    public func shot(at point: CGPoint, in shots: ShotList) -> Int? {
        guard let start = places.first(where: { $0.value.contains(point) })?.key, let index = shots.index(at: start) else { return nil }
        return shots[index].start == start ? start : nil
    }
}
