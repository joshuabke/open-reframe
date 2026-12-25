// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Finds the hard Cuts in pictures that arrive one by one. Everything it knows can be saved after any picture and goes
/// on from there. The method is described in "One pass over the Source" in docs/architecture.md.
struct CutSearch: Codable, Equatable, Sendable {
    /// 1 to begin with. Twice as much finds a Cut that changes the picture half as strongly.
    private let sensitivity: Double
    /// So many frames before and after a hit are looked at for the second check. A Source with 24 pictures per second
    /// may be stored with 60: there the neighbours of a frame often repeat a picture and say nothing about movement.
    private let reach: Int
    /// In so many frames the picture from before a flash has to be back.
    private let flash: Int

    private(set) var next: Int
    private var last: SmallPicture?
    /// Of the last `reach` frames.
    private var steps: [Step] = []
    /// Still to be checked, in order.
    private var hits: [Hit] = []
    private var cuts: [Int] = []
    /// From this frame on everything is black.
    private var blackFrom: Int?

    /// What happened between two frames.
    private struct Step: Codable, Equatable {
        var change: Double
        var likeness: Double
    }

    private struct Hit: Codable, Equatable {
        let frame: Int
        let step: Step
        /// The strongest change and the smallest likeness nearby.
        var around: Step
        /// The picture before, to see whether it comes back.
        let before: SmallPicture
        /// One of the pictures since then is black, or the hit itself is nearly white.
        var isFlash: Bool

        mutating func see(_ other: Step) {
            around.change = max(around.change, other.change)
            around.likeness = min(around.likeness, other.likeness)
        }

        /// The picture from before the flash is back. A new picture may well have half of its edges in common with it, so
        /// the change has to be undone as well.
        func isOver(with picture: SmallPicture) -> Bool {
            isFlash && picture.change(from: before) < step.change / 2 && before.likeness(to: picture) > 0.5
        }

        /// How far the hit stands out: how much stronger the change is than those nearby, and more so if the pictures
        /// nearby are alike and only these two are not.
        var weight: Double { step.change / max(around.change, 1) * (1 + max(around.likeness - step.likeness, 0)) }
    }

    /// - Parameter first: number of the first frame that will be added.
    init(first: Int, rate: FrameRate, sensitivity: Double = 1) {
        self.sensitivity = sensitivity
        next = first
        reach = max(1, Int((rate.framesPerSecond / 24).rounded(.up)))
        flash = max(1, Int((rate.framesPerSecond / 4).rounded(.up)))
    }

    mutating func add(_ picture: SmallPicture) {
        defer { (last, next) = (picture, next + 1) }
        blackFrom = picture.isBlack ? blackFrom ?? next : nil
        guard let last else { return }

        let change = picture.change(from: last)
        // Two pictures without any detail, black ones above all, are not alike in their noise.
        let step = Step(change: change, likeness: change < 1.5 ? 1 : picture.likeness(to: last))
        for index in hits.indices where next - hits[index].frame <= reach { hits[index].see(step) }
        if step.likeness < 0.75, change * sensitivity >= 6 {
            var hit = Hit(frame: next, step: step, around: Step(change: 0, likeness: 1), before: last, isFlash: picture.isWashedOut(from: last))
            steps.forEach { hit.see($0) }
            hits.append(hit)
        }
        steps = (steps + [step]).suffix(reach)

        // The picture from before the flash is back: neither its beginning nor its end was a Cut.
        if picture.isBlack { for index in hits.indices { hits[index].isFlash = true } }
        if let flashed = hits.firstIndex(where: { $0.frame < next && next - $0.frame <= flash && $0.isOver(with: picture) }) { hits.removeSubrange(flashed...) }
        while let first = hits.first, next - first.frame >= max(reach, flash) {
            if isCut(first) { cuts.append(first.frame) }
            hits.removeFirst()
        }
    }

    /// Edges of two different pictures lie in the same place by chance, if there are only a few long ones. The more they
    /// do, the more the hit has to stand out.
    private func isCut(_ hit: Hit) -> Bool { hit.weight * sensitivity >= 1.6 + 10 * max(hit.step.likeness - 0.4, 0) }

    /// Before this frame nothing changes any more: every hit there is decided, and black has ended.
    var settled: Int { min(hits.first?.frame ?? next, blackFrom ?? next) }
    var settledCuts: [Int] { cuts.filter { $0 < settled } }

    /// The Cuts, if no more pictures come. Black up to the end belongs to the Shot before it.
    var result: [Int] {
        (cuts + hits.filter(isCut).map(\.frame)).filter { $0 < blackFrom ?? .max }
    }
}
