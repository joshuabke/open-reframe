// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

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
        var crop = KeyCrop(cx: 0.5, cy: 0.5, s: 1)
        var confidence: Double
        var doubts: [Doubt] = []
        var movement: CropPath?
    }

    /// Less than this is no choice: both ratios are the same.
    private static let leastRoom = 0.002

    func result() -> Result {
        guard 1 - size > Self.leastRoom else { return Result(confidence: 1) }
        let tracks = Track.follow(sightings, sourceRatio: sourceRatio)
        let lasting = tracks.filter { isLasting($0.seen.count) }
        let faces = lasting.filter { isLasting($0.seen.count { $0.head.isFace }) }
        var result = if !faces.isEmpty { choose(faces, certainty: 0.95) }
            else if !lasting.isEmpty { choose(lasting, certainty: 0.75) }
            else { chooseByMovement(hasGlimpse: !tracks.isEmpty) }
        // The less a Crop cuts off, the less it can be wrong.
        result.confidence = 1 - (1 - result.confidence) * min(1, (1 - size) / 0.25)
        return result
    }

    // MARK: Faces and people

    /// A fifth of the pictures, and a single one only if there are hardly more: Vision sees a face in a bush now and then.
    private func isLasting(_ seen: Int) -> Bool {
        5 * seen >= sightings.count && seen >= min(2, (sightings.count + 2) / 3)
    }

    /// Large before small, lasting before short.
    private func weight(_ track: Track) -> Double {
        let size = track.seen.reduce(0) { $0 + $1.head.core.x.length } / Double(track.seen.count)
        return pow(size, 1.5) * pow(Double(track.seen.count) / Double(sightings.count), 2)
    }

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

    /// Share of the pictures in which the whole face is inside and most of the hair.
    private func inside(_ track: Track, _ place: (Track.Spot) -> (centre: Double, size: Double)) -> Double {
        Double(track.seen.count { spot in
            let place = place(spot)
            return visible(spot.head.core[axis], place.centre, place.size) > 0.9 && visible(spot.head.box[axis], place.centre, place.size) > 0.7
        }) / Double(track.seen.count)
    }

    private func choose(_ tracks: [Track], certainty: Double) -> Result {
        let most = tracks.map(weight).max()!
        // Whoever is less than half as large belongs to the background.
        let subjects = tracks.filter { weight($0) >= 0.35 * most }
        let weights = subjects.map(weight)
        // The most important one comes first. The others count only as long as he stays as visible as he can be.
        let main = weights.firstIndex(of: weights.max()!)!
        let need = 0.97 * best { cover(subjects[main], $0) }.highest
        let best = best { centre in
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
        let stay = group.reduce(0) { $0 + weights[$1] * inside(subjects[$1]) { _ in (centre, size) } } / grouped
        doubts.append((.subjectLeaves, max(0.25, stay * stay)))
        let rival = subjects.indices.filter { !group.contains($0) }.map { weights[$0] / weights[main] }.max() ?? 0
        doubts.append((.onlyOneFits, 1 - 0.6 * min(1, rival)))
        let seen = Double(Set(spots.map(\.sample)).count) / Double(sightings.count)
        doubts.append((.seldomSeen, min(1, seen / 0.85)))
        // A face says where it is in every picture, whatever the camera does. Shoulders are less exact.
        if camera.isFast, !spots.contains(where: \.head.isFace) { doubts.append((.cameraMoves, 0.8)) }
        result.doubt(doubts)
        result.movement = movement(of: subjects[main], still: inside(subjects[main]) { _ in (centre, size) })
        return result
    }

    /// The middle of all places, with a little more room above a head and where a face looks. The room comes from what is
    /// left over, so it never pushes the head out.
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

    private func chooseByMovement(hasGlimpse: Bool) -> Result {
        var nothing = Result(confidence: 0.1, doubts: [hasGlimpse ? .seldomSeen : .nothingFound])
        if camera.isFast {
            nothing.doubts.append(.cameraMoves)
            return nothing
        }
        let changes = sightings.compactMap(\.change).filter { !$0.isLost }
        let cells = changes.reduce(0) { $0 + $1.columns * $1.rows }, moved = changes.reduce(0) { $0 + $1.moved.count }
        // Hardly anything, only now and then, or everywhere: then it is no subject.
        guard 250 * moved >= cells, 2 * moved <= cells, 3 * changes.count(where: { !$0.moved.isEmpty }) >= changes.count, moved > 0 else { return nothing }

        // How much of the movement lies in each part of the axis.
        let parts = axis == .x ? changes[0].columns : changes[0].rows
        var share = [Double](repeating: 0, count: parts)
        for change in changes { for cell in change.moved { share[axis == .x ? cell % change.columns : cell / change.columns] += 1 / Double(moved) } }
        let span = { (part: Int) in Double(part) / Double(parts) ... Double(part + 1) / Double(parts) }
        let value = { (centre: Double) in share.indices.reduce(0) { $0 + share[$1] * visible(span($1), centre, size) } }
        let best = best(value)
        // Where the tenth and the last tenth of it begin.
        var (sum, low, high) = (0.0, 0, parts - 1)
        for part in 0 ..< parts {
            if sum <= 0.1 { low = part }
            if sum < 0.9 { high = part }
            sum += share[part]
        }
        let centre = best.closest(to: (span(low).lowerBound + span(high).upperBound) / 2)
        // Movement all over the picture gives as much as the Crop is large, and that says nothing.
        let concentration = (value(centre) - size) / (1 - size)
        guard concentration > 0.7 else { return nothing }
        return Result(crop: key(centre), confidence: 0.7 * concentration + 0.02)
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
        let seconds = Double(count) / formula.rate.framesPerSecond
        guard seconds >= 2, camera.isStill, 5 * subject.seen.count >= 4 * sightings.count else { return nil }
        let edge = max(1, sightings.count / 6)
        let first = subject.seen.filter { $0.sample < edge }, last = subject.seen.filter { $0.sample >= sightings.count - edge }
        guard !first.isEmpty, !last.isEmpty else { return nil }
        let ends = [first, last].map { limited(ideal(for: $0, gaze: subject.gaze)) }
        guard abs(ends[1] - ends[0]) >= 0.5 * size else { return nil }
        let path = CropPath(start: key(ends[0]), end: key(ends[1]))
        let follows = inside(subject) { spot in
            let crop = formula.crop(path, zoom: 1, at: sightings[spot.sample].frame, of: count)
            return axis == .x ? (crop.cx, crop.w) : (crop.cy, crop.h)
        }
        return follows >= 0.9 && follows >= still ? path : nil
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

    private func best(_ value: (Double) -> Double) -> Best {
        let steps = 400
        let places = (0 ... steps).map { size / 2 + (1 - size) * Double($0) / Double(steps) }
        let values = places.map(value)
        let highest = values.max()!
        let good = Set(places.indices.filter { values[$0] >= 0.98 * highest })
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
    }

    var seen: [Spot]

    var gaze: Double {
        let faces = seen.filter(\.head.isFace)
        return faces.isEmpty ? 0 : faces.reduce(0) { $0 + $1.head.gaze } / Double(faces.count)
    }

    static func follow(_ sightings: [Sighting], sourceRatio: Double) -> [Track] {
        var tracks: [Track] = []
        for (sample, sighting) in sightings.enumerated() {
            var free = Set(tracks.indices)
            for head in heads(in: sighting, sourceRatio: sourceRatio).sorted(by: { $0.box.x.length > $1.box.x.length }) {
                let distance = { (index: Int) -> Double in
                    let last = tracks[index].seen.last!
                    let (a, b) = (head.box, last.head.box)
                    let (small, large) = (min(a.x.length, b.x.length), max(a.x.length, b.x.length))
                    guard large < 2 * small else { return .infinity }
                    let way = hypot(a.x.middle - b.x.middle, (a.y.middle - b.y.middle) / sourceRatio) / large
                    // The longer nobody was seen, the further he may have gone.
                    return way < min(0.8 + 0.2 * Double(sample - last.sample), 1.6) ? way : .infinity
                }
                let spot = Spot(sample: sample, head: head)
                if let index = free.min(by: { distance($0) < distance($1) }), distance(index) < .infinity {
                    tracks[index].seen.append(spot)
                    free.remove(index)
                } else {
                    tracks.append(Track(seen: [spot]))
                }
            }
        }
        return tracks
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
            return Head(box: box, core: core, isFace: true, gaze: face.gaze)
        }
        let others = sighting.people.filter { person in !sighting.faces.contains { person.contains(x: $0.box.x.middle, y: $0.box.y.middle) } }
        return faces + others.map { person in
            // The head is about half as wide as the shoulders and a little higher than wide.
            let width = 0.55 * person.x.length, height = min(1.3 * width * sourceRatio, person.y.length)
            let box = Box(x: person.x.middle - width / 2 ... person.x.middle + width / 2, y: person.y.lowerBound ... person.y.lowerBound + height)
            return Head(box: box, core: box, isFace: false, gaze: 0)
        }
    }
}
