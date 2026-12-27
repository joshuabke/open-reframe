// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import CoreGraphics
import Testing
@testable import ReframeCore

struct PicturePlacesTests {
    /// Two in each row.
    private func place(_ index: Int) -> CGRect { CGRect(x: index % 2 * 110, y: index / 2 * 200, width: 100, height: 180) }
    private func middle(_ index: Int) -> CGPoint { CGPoint(x: place(index).midX, y: place(index).midY) }

    /// A Shot is split and joined again by undo, in the list that shows them.
    @Test func afterUndoTheRightShotIsFound() {
        let list = ShotList(range: 0 ..< 100, cuts: [20, 40, 60]), split = list.split(at: 10)
        var places = PicturePlaces()
        for (index, shot) in split.enumerated() { places.set(place(index), of: shot.start) }
        #expect((0 ..< 5).map { places.shot(at: middle($0), in: split) } == [0, 10, 20, 40, 60])
        #expect(places.shot(at: CGPoint(x: 105, y: 50), in: split) == nil && places.size == CGSize(width: 100, height: 180))

        // Where the last one was there is nothing now, also before the list is laid out anew.
        #expect(places.shot(at: middle(1), in: list) == nil)
        for (index, shot) in list.enumerated().dropFirst() { places.set(place(index), of: shot.start) }
        #expect((0 ..< 5).map { places.shot(at: middle($0), in: list) } == [0, 20, 40, 60, nil])
    }

    /// More Shots are found, and the tile of the search goes out of sight without a word. There is a Shot now.
    @Test func theTileOfTheSearchGoesOutOfSight() {
        let list = ShotList(range: 0 ..< 100, cuts: [20, 40, 60])
        var places = PicturePlaces()
        for (index, shot) in list.enumerated().prefix(2) { places.set(place(index), of: shot.start) }
        places.setSearch(place(2))
        #expect(places.isSearch(at: middle(2)) && !places.isSearch(at: middle(1)))
        places.set(place(2), of: 40)
        #expect(!places.isSearch(at: middle(2)) && places.shot(at: middle(2), in: list) == 40)
        // Back in sight, further down.
        places.setSearch(place(4))
        #expect(places.isSearch(at: middle(4)))
        places.setSearch(nil)
        #expect(!places.isSearch(at: middle(4)))
    }

    @Test func theFirstOneThatIsSeen() {
        var places = PicturePlaces()
        for index in 0 ..< 6 { places.set(place(index), of: index * 20) }
        #expect(places.first(in: 0 ... 1000) == 0 && places.first(in: 10 ... 400) == 40 && places.first(in: 10 ... 300) == nil)
        #expect(places.place(of: 60) == place(3) && places.place(of: 61) == nil)
    }

    /// A picture that is out of sight says nothing when it moves.
    @Test func aPictureOutOfSightDoesNotCount() {
        let list = ShotList(range: 0 ..< 100, cuts: [20, 40, 60]), split = list.split(at: 10)
        var places = PicturePlaces()
        for (index, shot) in list.enumerated() { places.set(place(index), of: shot.start) }
        // The one that starts at 60 has gone into the next row.
        for (index, shot) in split.enumerated().prefix(4).reversed() { places.set(place(index), of: shot.start) }
        #expect((0 ..< 4).map { places.shot(at: middle($0), in: split) } == [0, 10, 20, 40])
    }
}
