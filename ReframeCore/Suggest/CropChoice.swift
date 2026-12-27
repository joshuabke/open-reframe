// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import simd

/// Chooses the Crop of a Shot from what was seen in its pictures. No pictures here, only places.
///
/// The largest Crop fills the picture in one direction, so there is only one number to find: where its centre lies on the
/// other axis.
struct CropChoice {
    private let formula: CropFormula
    private let sourceRatio: Double
    /// Frames of the Shot.
    private let count: Int
    private let sightings: [Sighting]
    private let axis: Axis
    /// Length of the Crop on the axis.
    private let size: Double

    init(formula: CropFormula, sourceRatio: Double, count: Int, sightings: [Sighting]) {
        (self.formula, self.sourceRatio, self.count, self.sightings) = (formula, sourceRatio, count, sightings)
        (axis, size) = formula.w < 1 ? (.x, formula.w) : (.y, formula.h)
    }

    struct Result: Equatable {
        /// The centre, where there is nothing to choose.
        var crop = KeyCrop(cx: 0.5, cy: 0.5, s: 1)
        var confidence: Double
        var doubts: [Doubt] = []
        var movement: CropPath?
    }

    /// Less than this is no choice: both ratios are the same.
    private static let leastRoom = 0.002

    /// Nil if there is no Subject. Then no place is better than another. In a long Shot with many people this takes a
    /// moment, so it stops when its task is cancelled.
    func result() throws -> Result? {
        guard 1 - size > Self.leastRoom else { return Result(confidence: 1) }
        let tracks = try Track.follow(sightings, sourceRatio: sourceRatio)
        let lasting = tracks.filter { isLasting($0.seen.count) }
        let hasFace = { (track: Track) in isLasting(track.seen.count { $0.head.isFace }) }
        var faces = lasting.filter(hasFace), others = lasting.filter { !hasFace($0) }
        // Whoever runs through the picture is somebody new in every one of them. All of these together are one more person.
        let runner = Track.unfollowed(tracks.filter { !isLasting($0.seen.count) })
        if lasting.isEmpty ? 5 * runner.seen.count >= sightings.count : isLasting(runner.seen.count) {
            // They may also be mistakes, so they come before somebody who was followed only if they are worth more.
            let isFirst = lasting.allSatisfy { weight($0, by: \.box) < weight(runner, by: \.box) }
            if isFirst, hasFace(runner) { faces.append(runner) } else { others.append(runner) }
        }
        let heads = tracks.flatMap(\.seen)
        let choice = if !faces.isEmpty { try choose(faces, beside: others, among: heads, certainty: 0.95) }
            else if !others.isEmpty { try choose(others, beside: [], among: heads, certainty: 0.75) }
            else { try chooseByMovement() }
        guard var result = choice else { return nil }
        // The less a Crop cuts off, the less it can be wrong.
        result.confidence = 1 - (1 - result.confidence) * min(1, (1 - size) / 0.25)
        return result
    }

    /// Both ends of a Movement.
    func movement() throws -> CropPath? { try result()?.movement }

    // MARK: Faces and people

    /// A fifth of the pictures, and a single one only if there are hardly more: Vision sees a face in a bush now and then.
    private func isLasting(_ seen: Int) -> Bool {
        5 * seen >= sightings.count && seen >= min(2, (sightings.count + 2) / 3)
    }

    /// Large before small, lasting before short.
    private func weight(_ track: Track, by part: KeyPath<Track.Head, Box> = \.core) -> Double {
        let size = track.seen.reduce(0) { $0 + $1.head[keyPath: part].x.length } / Double(track.seen.count)
        return pow(size, 1.5) * pow(Double(track.seen.count) / Double(sightings.count), 2)
    }

    /// Up to this weight, compared with the main person, somebody belongs to the background: half as wide, seen as long.
    private static let background = 0.35

    /// How much somebody counts beside the main person, 0 to 1, by his weight compared with that one's. It goes down evenly
    /// to the background, so a hair's breadth never decides that he does not count at all.
    /// - Parameter equal: from this weight on he counts in full. One and the same face measures up to a seventh less in one
    /// picture than in the next, and that much narrower gives 0.8. A head without a face is only a guess from the shoulders,
    /// so there it takes the same size.
    private func rank(_ weight: Double, equal: Double = 0.8) -> Double { min(1, max(0, (weight - Self.background) / (equal - Self.background))) }

    /// The share of a span that is visible. A head that is larger than the Crop can fill it at most.
    private func visible(_ span: ClosedRange<Double>, _ centre: Double, _ size: Double) -> Double {
        let overlap = min(span.upperBound, centre + size / 2) - max(span.lowerBound, centre - size / 2)
        return min(1, max(0, overlap) / min(span.length, size))
    }

    /// Mean over the pictures in which the subject was seen, the face counting more than the hair. Half a head counts far
    /// less than half, so the Crop does not stop between two people and cut both.
    private func cover(_ track: Track, _ centre: Double) -> Double {
        track.seen.reduce(0) { sum, spot in
            sum + pow((2 * visible(spot.head.core[axis], centre, size) + visible(spot.head.box[axis], centre, size)) / 3, 3)
        } / Double(track.seen.count)
    }

    /// Share of the pictures in which the face is inside, or as much of it as this Crop can hold. Hair that is cut is no
    /// reason to look for a better place: `cover` has already found the one that shows most of it.
    private func inside(_ track: Track, _ place: (Track.Spot) -> (centre: Double, size: Double)) -> Double {
        Double(track.seen.count { isInside($0, place($0)) }) / Double(track.seen.count)
    }

    private func isInside(_ spot: Track.Spot, _ place: (centre: Double, size: Double)) -> Bool {
        visible(spot.head.core[axis], place.centre, place.size) > 0.9
    }

    /// The pictures in which nobody of the group was found, but somebody of the size of the main person: inside this Crop, or
    /// only outside. Most likely it is the same one, who went too fast to be followed.
    private func elsewhere(_ heads: [Track.Spot], than group: Set<Int>, like main: Track, _ centre: Double) -> (inside: Double, outside: Double) {
        let width = main.seen.reduce(0) { $0 + $1.head.box.x.length } / Double(main.seen.count)
        // For each picture, whoever counts most.
        var inside = [Double](repeating: 0, count: sightings.count), outside = inside
        for spot in heads where !group.contains(spot.sample) {
            let rank = rank(pow(spot.head.box.x.length / width, 1.5))
            if isInside(spot, (centre, size)) {
                inside[spot.sample] = max(rank, inside[spot.sample])
            } else {
                outside[spot.sample] = max(rank, outside[spot.sample])
            }
        }
        return (inside.reduce(0, +), zip(outside, inside).reduce(0) { $0 + max(0, $1.0 - $1.1) })
    }

    /// - Parameter others: people without a face. The Crop is not for them, but they may be as important.
    /// - Parameter heads: all that were seen, whether they could be followed or not.
    private func choose(_ tracks: [Track], beside others: [Track], among heads: [Track.Spot], certainty: Double) throws -> Result {
        let most = tracks.map { weight($0) }.max()!
        // Whoever is less than half as large belongs to the background.
        let subjects = tracks.filter { weight($0) >= Self.background * most }
        let weights = subjects.map { weight($0) }
        // The most important one comes first. The others count only as long as he stays as visible as he can be.
        let main = weights.firstIndex(of: weights.max()!)!
        let need = try 0.99 * best { cover(subjects[main], $0) }.highest
        let best = try best { centre in
            cover(subjects[main], centre) < need ? 0 : zip(subjects, weights).reduce(0) { $0 + $1.1 * cover($1.0, centre) }
        }
        // The group that this Crop is for, and the others.
        let covers = subjects.map { cover($0, best.top) }
        let group = subjects.indices.filter { covers[$0] >= 0.5 || $0 == main }
        let gaze = group.reduce(0) { $0 + weights[$1] * subjects[$1].gaze } / group.reduce(0) { $0 + weights[$1] }
        let spots = group.flatMap { subjects[$0].seen }
        let centre = best.closest(to: ideal(for: spots, gaze: gaze))

        var result = Result(crop: key(centre), confidence: certainty)
        var doubts: [(Doubt, Double)] = []
        let grouped = group.reduce(0) { $0 + weights[$1] }
        let pictures = Set(spots.map(\.sample)), found = Double(pictures.count)
        let more = elsewhere(heads, than: pictures, like: subjects[main], centre)
        let held = group.reduce(0) { $0 + weights[$1] * inside(subjects[$1]) { _ in (centre, size) } } / grouped
        let stay = (held * found + more.inside) / (found + more.inside + more.outside)
        doubts.append((.subjectLeaves, max(0.25, stay * stay * stay)))
        // Somebody who is never there together with the group has been counted already. Without a face only the whole head
        // can be compared.
        let isBeside = { (track: Track) in track.seen.contains { pictures.contains($0.sample) } }
        let whole = weight(subjects[main], by: \.box)
        let faces = subjects.indices.filter { !group.contains($0) && isBeside(subjects[$0]) }.map { rank(weights[$0] / weights[main]) }
        let backs = others.filter { cover($0, centre) < 0.5 && isBeside($0) }.map { rank(weight($0, by: \.box) / whole, equal: 1) }
        doubts.append((.onlyOneFits, 1 - 0.6 * max(faces.max() ?? 0, backs.max() ?? 0)))
        doubts.append((.seldomSeen, min(1, (found + more.inside) / Double(sightings.count) / 0.85)))
        // A face says where it is in every picture, whatever the camera does. Shoulders are less exact.
        if camera.isFast, !spots.contains(where: \.head.isFace) { doubts.append((.cameraMoves, 0.6)) }
        result.doubt(doubts)
        result.movement = movement(of: subjects[main], still: inside(subjects[main]) { _ in (centre, size) })
        return result
    }

    /// The middle of all places, with a little more room where a face looks and a little less above a head than below. The
    /// room comes from what is left over, so it never pushes the head out.
    private func ideal(for spots: [Track.Spot], gaze: Double) -> Double {
        let reach = { (box: (Track.Head) -> Box) in
            let low = spots.map { box($0.head)[axis].lowerBound }.sorted(), high = spots.map { box($0.head)[axis].upperBound }.sorted()
            // Without the few places at the outside, which may be mistakes.
            let cut = spots.count / 20
            return low[cut] ... max(low[cut], high[high.count - 1 - cut])
        }
        let span = reach(\.box)
        // If the head is larger than the Crop, eyes and mouth matter more than the hair.
        guard span.length < size else { return reach(\.core).middle }
        return span.middle + (size - span.length) * (axis == .x ? 0.35 * gaze : 0.15)
    }

    // MARK: Whatever moves

    /// Less than this share of all cells is noise.
    private func isEnough(_ changes: [PictureChange]) -> Bool {
        let moved = changes.reduce(0) { $0 + $1.moved.count }
        return moved > 0 && 250 * moved >= changes.reduce(0) { $0 + $1.columns * $1.rows }
    }

    /// How much moved in each part of the axis.
    private struct Profile {
        /// How much in all parts before this border.
        private var sums: [Double]

        init(_ parts: [Double]) { sums = parts.reduce(into: [0]) { $0.append($0.last! + $1) } }

        var all: Double { sums.last! }

        /// Of all that moved, the share that a Crop holds.
        func share(_ centre: Double, _ size: Double) -> Double { (sum(to: centre + size / 2) - sum(to: centre - size / 2)) / all }

        /// Half of what this Crop holds lies before it, the other half behind.
        func middle(_ centre: Double, _ size: Double) -> Double {
            let half = (sum(to: centre - size / 2) + sum(to: centre + size / 2)) / 2, part = max(1, sums.firstIndex { $0 >= half }!)
            return (Double(part - 1) + (half - sums[part - 1]) / (sums[part] - sums[part - 1])) / Double(sums.count - 1)
        }

        private func sum(to place: Double) -> Double {
            let border = min(max(place, 0), 1) * Double(sums.count - 1), part = min(Int(border), sums.count - 2)
            return sums[part] + (sums[part + 1] - sums[part]) * (border - Double(part))
        }
    }

    /// The same change in a twenty-fifth of a second is about eight times as fast as in a third of a second. So what is fast
    /// counts more than what is large: hands on the keys more than the body that sways behind them.
    private static let quick = 8.0

    /// The Crop that holds as much of the movement in the whole Shot as one can. If it is wider than any Crop, that is still
    /// the best one. Nil only if hardly anything moves.
    private func chooseByMovement() throws -> Result? {
        guard isEnough(\.change) || isEnough(\.quick) else { return nil }
        // For each picture in which something moves, and for all together.
        let parts = sightings.compactMap(parts).filter { $0.contains { $0 > 0 } }
        let pictures = parts.map(Profile.init)
        let whole = Profile(parts.dropFirst().reduce(parts[0]) { zip($0, $1).map(+) })
        // Movement has no clear edge, so a little less of it is no worse. Then the middle of what the best Crop holds decides.
        let most = try best { whole.share($0, size) }.closest(to: whole.middle(0.5, 1))
        let centre = try best(nearly: 0.95) { whole.share($0, size) }.closest(to: whole.middle(most, size))
        let share = whole.share(centre, size)

        var result = Result(crop: key(centre), confidence: 0.75, movement: movementOfAreas(still: centre))
        // As much again in a place that this Crop does not touch.
        let beside = places.filter { abs($0 - centre) >= size }.map { whole.share($0, size) }.max() ?? 0
        // What each picture alone would have in its own best Crop. If that is much more, it moves from place to place.
        let own = try pictures.reduce(0) { sum, picture in sum + picture.all * (try best { picture.share($0, size) }.highest) } / whole.all
        result.doubt([
            (.onlyOneFits, 1 - 0.6 * min(1, max(0, (beside / share - 0.5) / 0.3))),
            (.subjectLeaves, max(0.25, pow(min(1, share / own / 0.8), 3))),
            (.seldomSeen, min(1, Double(pictures.count) / Double(sightings.count - 1) / 0.4)),
            // Then nobody knows what moved in these pictures.
            (.cameraMoves, 4 * sightings.count { $0.quick?.isLost == true } > sightings.count ? 0.6 : 1),
        ])
        return result
    }

    /// Less than this share of all cells is noise.
    private func isEnough(_ kind: KeyPath<Sighting, PictureChange?>) -> Bool {
        let changes = sightings.compactMap { $0[keyPath: kind] }.filter { !$0.isLost }
        let moved = changes.reduce(0) { $0 + $1.moved.count }
        return moved > 0 && 250 * moved >= changes.reduce(0) { $0 + $1.columns * $1.rows }
    }

    /// How much moved in each part of the axis up to this picture.
    private func parts(_ sighting: Sighting) -> [Double]? {
        guard let change = sighting.change, let quick = sighting.quick else { return nil }
        var parts = [Double](repeating: 0, count: axis == .x ? change.columns : change.rows)
        for (change, weight) in [(change, 1), (quick, Self.quick)] {
            for area in change.moved { parts[axis == .x ? area.cell % change.columns : area.cell / change.columns] += weight * area.strength }
        }
        return parts
    }

    // MARK: Camera

    private var camera: (isStill: Bool, isFast: Bool) {
        let changes = sightings.compactMap(\.change)
        guard !changes.isEmpty else { return (true, false) }
        let lost = changes.count { $0.isLost }
        let known = changes.filter { !$0.isLost }
        let seconds = Double(sightings.last!.frame - sightings[0].frame) / formula.rate.framesPerSecond * Double(known.count) / Double(changes.count)
        let speed = known.reduce(0) { $0 + $1.travel } / max(seconds, 1 / formula.rate.framesPerSecond)
        var (place, reach) = ((x: 0.0, y: 0.0), 0.0)
        for change in known {
            place = (place.x + change.shift.x, place.y + change.shift.y)
            reach = max(reach, hypot(place.x, place.y))
        }
        return (lost == 0 && reach < 0.03 && speed < 0.05, 4 * lost > changes.count || speed > 0.12)
    }

    // MARK: Movement

    /// Both ends of a Movement that follows the subject. Only if it goes from one place to another and the Crop, moving as
    /// the formula does it, keeps up with it.
    private func movement(of subject: Track, still: Double) -> CropPath? {
        guard isLongAndStill, 5 * subject.seen.count >= 4 * sightings.count else { return nil }
        let edge = max(1, sightings.count / 6)
        let first = subject.seen.filter { $0.sample < edge }, last = subject.seen.filter { $0.sample >= sightings.count - edge }
        guard !first.isEmpty, !last.isEmpty else { return nil }
        guard let path = path([first, last].map { ideal(for: $0, gaze: subject.gaze) }) else { return nil }
        let follows = inside(subject) { place(path, at: sightings[$0.sample].frame) }
        return follows >= 0.9 && follows >= still ? path : nil
    }

    /// The same for whatever moves in front of a still camera without being a person. Not if it moves everywhere.
    /// - Parameter still: centre of the still Crop.
    private func movementOfAreas(still: Double) -> CropPath? {
        guard isLongAndStill else { return nil }
        // What has moved lies where it was in the picture before and where it is now, so on average it belongs in between.
        let spots = zip(sightings, sightings.dropFirst()).compactMap { before, now -> (frame: Int, places: [ClosedRange<Double>])? in
            guard let change = now.change, !change.moved.isEmpty else { return nil }
            return ((before.frame + now.frame) / 2, change.moved.map { change.span(of: $0, axis) })
        }
        guard 5 * spots.count >= 4 * (sightings.count - 1) else { return nil }
        let edge = max(1, count / 6)
        let ends = [spots.filter { $0.frame < edge }, spots.filter { $0.frame >= count - edge }].map { $0.flatMap(\.places).map(\.middle) }
        guard ends.allSatisfy({ !$0.isEmpty }), let path = path(ends.map { $0.reduce(0, +) / Double($0.count) }) else { return nil }
        let held = { (crop: (Int) -> (centre: Double, size: Double)) in
            spots.reduce(0) { sum, spot in
                let (centre, size) = crop(spot.frame)
                return sum + spot.places.reduce(0) { $0 + visible($1, centre, size) } / Double(spot.places.count)
            } / Double(spots.count)
        }
        let follows = held { place(path, at: $0) }
        // Movement all over the picture gives as much as the Crop is large, and that says nothing.
        return (follows - size) / (1 - size) > 0.7 && follows >= held { _ in (still, size) } ? path : nil
    }

    private var isLongAndStill: Bool { Double(count) / formula.rate.framesPerSecond >= 2 && camera.isStill }

    /// From one centre to another. Nil if they are less than half a Crop apart.
    private func path(_ centres: [Double]) -> CropPath? {
        let ends = centres.map(limited)
        return abs(ends[1] - ends[0]) >= 0.5 * size ? CropPath(start: key(ends[0]), end: key(ends[1])) : nil
    }

    private func place(_ path: CropPath, at frame: Int) -> (centre: Double, size: Double) {
        let crop = formula.crop(Framing(path: path), at: frame, in: 0 ..< count)
        return axis == .x ? (crop.cx, crop.w) : (crop.cy, crop.h)
    }

    // MARK: The axis

    private func limited(_ centre: Double) -> Double { min(max(centre, size / 2), 1 - size / 2) }

    private func key(_ centre: Double) -> KeyCrop {
        axis == .x ? KeyCrop(cx: centre, cy: 0.5, s: 1) : KeyCrop(cx: 0.5, cy: centre, s: 1)
    }

    private struct Best {
        /// Where the value is highest.
        var top: Double
        var highest: Double
        /// All places that are as good or nearly.
        var good: [Double]
        func closest(to ideal: Double) -> Double { good.min { abs($0 - ideal) < abs($1 - ideal) }! }
    }

    /// All centres that are tried.
    private var places: [Double] {
        let steps = 400
        return (0 ... steps).map { (step: Int) -> Double in size / 2 + (1 - size) * Double(step) / Double(steps) }
    }

    /// - Parameter nearly: from this share of the highest value on a place is as good.
    private func best(nearly: Double = 0.995, _ value: (Double) -> Double) throws -> Best {
        let places = places
        let values = try places.map { place in
            try Task.checkCancellation()
            return value(place)
        }
        let highest = values.max()!
        let good = Set(places.indices.filter { values[$0] >= nearly * highest })
        // The good places next to the best one. Others, on the far side of a worse one, are another choice.
        let top = values.firstIndex(of: highest)!
        var (from, to) = (top, top)
        while good.contains(from - 1) { from -= 1 }
        while good.contains(to + 1) { to += 1 }
        return Best(top: places[top], highest: highest, good: Array(places[from ... to]))
    }
}

extension CropChoice.Result {
    /// Every factor lowers the Confidence. Those that matter are named, the strongest first.
    fileprivate mutating func doubt(_ factors: [(Doubt, Double)]) {
        for factor in factors { confidence *= factor.1 }
        doubts = factors.filter { $0.1 < 0.9 }.sorted { $0.1 < $1.1 }.map(\.0)
    }
}

/// One head through the pictures of a Shot. A person who turns away is still the same one.
struct Track {
    struct Head {
        /// With hair, ears and chin.
        var box: Box
        /// Eyes, nose and mouth.
        var core: Box
        /// Seen as a face, not only guessed from the shoulders.
        var isFace: Bool
        var gaze: Double
    }

    struct Spot {
        /// Index of the picture among those that were looked at.
        var sample: Int
        var head: Head
        /// Middle of the head, in widths of the picture.
        var place: SIMD2<Double>
        /// How far the camera has moved since the first picture, in widths of the picture.
        var camera: SIMD2<Double>
    }

    var seen: [Spot]

    var gaze: Double {
        let faces = seen.filter(\.head.isFace)
        return faces.isEmpty ? 0 : faces.reduce(0) { $0 + $1.head.gaze } / Double(faces.count)
    }

    /// For so many pictures, five seconds, everybody is expected to come back, and after that whoever was there long enough:
    /// up to four times as long as he was seen. Who is gone for longer was there for less than a fifth of the time, too
    /// short to last. Without a limit a long Shot would compare every head with everybody there ever was.
    private var longestGap: Int { max(15, 4 * seen.count) }

    static func follow(_ sightings: [Sighting], sourceRatio: Double) throws -> [Track] {
        var tracks: [Track] = []
        // Those that may go on.
        var open: [Int] = []
        var camera = SIMD2<Double>.zero
        for (sample, sighting) in sightings.enumerated() {
            try Task.checkCancellation()
            open.removeAll { sample - tracks[$0].seen.last!.sample > tracks[$0].longestGap }
            if let change = sighting.change { camera += SIMD2(change.shift.x, change.shift.y) }
            let isLost = sighting.change?.isLost ?? false
            let spots = heads(in: sighting, sourceRatio: sourceRatio).map { head in
                Spot(sample: sample, head: head, place: SIMD2(head.box.x.middle, head.box.y.middle / sourceRatio), camera: camera)
            }
            let known = Matching.pairs(spots.map { spot in open.map { tracks[$0].way(to: spot, isLost: isLost) } })
            for (spot, index) in zip(spots, known) {
                if let index {
                    tracks[open[index]].seen.append(spot)
                } else {
                    open.append(tracks.count)
                    tracks.append(Track(seen: [spot]))
                }
            }
        }
        return tracks
    }

    /// The largest head of each picture, as if it were one person.
    static func unfollowed(_ tracks: [Track]) -> Track {
        var largest: [Int: Spot] = [:]
        for spot in tracks.lazy.flatMap(\.seen) where spot.head.box.x.length > largest[spot.sample]?.head.box.x.length ?? 0 { largest[spot.sample] = spot }
        return Track(seen: largest.values.sorted { $0.sample < $1.sample })
    }

    /// How far this head is from where the person should be by now, in widths of a head. Nil if it is somebody else.
    /// - Parameter isLost: how the camera moved is not known.
    private func way(to spot: Spot, isLost: Bool) -> Double? {
        let last = seen[seen.count - 1]
        let widths = [spot.head.box.x.length, last.head.box.x.length]
        let head = widths.max()!
        guard head < 2 * widths.min()! else { return nil }
        // Once in the picture, where a camera that follows somebody holds him, and once in front of the camera, where
        // somebody who stands still stays.
        let ways = [spot.place - last.place, spot.place + spot.camera - last.place - last.camera]
        let nearest = ways.map(simd_length).min()! / head
        // The longer nobody was seen, the further he may have gone.
        let gap = Double(min(spot.sample - last.sample, 5)), more = 0.2 * (gap - 1)
        // Between two pictures somebody walks about two heads. Whoever has been seen twice goes on like that, so the limit
        // is close for him, and two people who stand next to each other or cross stay two.
        guard seen.count > 1, !isLost else { return nearest < 2.6 + more ? nearest : nil }
        let before = seen[seen.count - 2], time = Double(last.sample - before.sample)
        let steps = [last.place - before.place, last.place + last.camera - before.place - before.camera].map { $0 / time }
        let expected = zip(ways, steps).map { simd_length($0 - gap * $1) }.min()! / head
        let speed = steps.map(simd_length).min()! / head
        return min(nearest, expected) < 1.4 + 0.6 * min(speed, 2) + more ? expected : nil
    }

    private static func heads(in sighting: Sighting, sourceRatio: Double) -> [Head] {
        let faces = sighting.faces.map { face in
            let (x, y) = (face.box.x, face.box.y)
            // Vision goes by eyes, nose and mouth. The more a face turns to the side, the more of the head is behind it.
            let turn = abs(face.gaze), (front, back) = ((0.15 - 0.3 * turn) * x.length, (0.15 + 0.7 * turn) * x.length)
            let (left, right) = face.gaze > 0 ? (back, front) : (front, back)
            let box = Box(x: x.lowerBound - left ... x.upperBound + right, y: y.lowerBound - 0.35 * y.length ... y.upperBound + 0.1 * y.length)
            // Seen from the side, the box of the face begins in front of the nose.
            let core = Box(x: x.clamped(to: box.x), y: y)
            return Head(box: box.inPicture, core: core.inPicture, isFace: true, gaze: face.gaze)
        }
        let others = sighting.people.filter { person in !sighting.faces.contains { person.contains(x: $0.box.x.middle, y: $0.box.y.middle) } }
        return faces + others.map { person in
            // The head is about half as wide as the shoulders and a little higher than wide.
            let width = 0.55 * person.x.length, height = min(1.3 * width * sourceRatio, person.y.length)
            let box = Box(x: person.x.middle - width / 2 ... person.x.middle + width / 2, y: person.y.lowerBound ... person.y.lowerBound + height)
            return Head(box: box.inPicture, core: box.inPicture, isFace: false, gaze: 0)
        }
    }
}
