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
    private var lastButOne: SmallPicture?
    /// Black or white pictures up to now, and the picture before them.
    private var gap: Gap?
    private var bars: BarMemory
    /// As far back as the frames before a gap that are looked at.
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

    private struct Gap: Codable, Equatable {
        let before: SmallPicture
        var length: Int
    }

    private struct Hit: Codable, Equatable {
        let frame: Int
        /// The first frame that shows nothing but the new picture. Later than `frame` if that one is a mixture.
        let end: Int
        let step: Step
        /// The strongest change and the smallest likeness nearby.
        var around: Step
        /// How often a change nearby counts, if the hit reaches across more than one step.
        var spread = 1.0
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
        func isOver(with picture: SmallPicture, _ used: Double) -> Bool {
            isFlash && picture.change(from: before) / used < step.change / 2 && before.likeness(to: picture) > 0.5
        }

        /// How far the hit stands out: how much stronger the change is than those nearby, and more so if the pictures
        /// nearby are alike and only these two are not.
        var weight: Double { step.change / max(around.change * spread, 1) * (1 + max(around.likeness - step.likeness, 0)) }
    }

    /// - Parameter first: number of the first frame that will be added.
    init(first: Int, rate: FrameRate, sensitivity: Double = 1) {
        self.sensitivity = sensitivity
        next = first
        reach = max(1, Int((rate.framesPerSecond / 24).rounded(.up)))
        flash = max(1, Int((rate.framesPerSecond / 4).rounded(.up)))
        bars = BarMemory(length: Int((rate.framesPerSecond / 2).rounded(.up)))
    }

    mutating func add(_ picture: SmallPicture) {
        let isBlank = picture.isBlack || picture.isWhite
        defer {
            if !isBlank { gap = nil } else if gap != nil { gap?.length += 1 } else if let last, !last.isBlack, !last.isWhite { gap = Gap(before: last, length: 1) }
            (lastButOne, last, next) = (last, picture, next + 1)
        }
        blackFrom = picture.isBlack ? blackFrom ?? next : nil
        if !picture.isBlack { bars.see(picture.bars) }
        guard let last else { return }

        // Bars never change. With them in the mean, a Cut in a narrow picture would look like a small change.
        let used = picture.share(without: bars.narrowest)
        let change = picture.change(from: last) / used
        // Two pictures without any detail, black ones above all, are not alike in their noise.
        let step = Step(change: change, likeness: change < 1.5 ? 1 : picture.likeness(to: last))
        for index in hits.indices where next - hits[index].end <= reach { hits[index].see(step) }
        if step.likeness < 0.75, change * sensitivity >= 6 {
            var hit = Hit(frame: next, end: next, step: step, around: Step(change: 0, likeness: 1), before: last, isFlash: picture.isWashedOut(from: last))
            steps.suffix(reach).forEach { hit.see($0) }
            hits.append(hit)
        }

        // The picture from before the flash is back: neither its beginning nor its end was a Cut.
        if picture.isBlack { for index in hits.indices { hits[index].isFlash = true } }
        if let flashed = hits.firstIndex(where: { $0.frame < next && next - $0.frame <= flash && $0.isOver(with: picture, used) }) { hits.removeSubrange(flashed...) }
        look(across: picture, isBlank, step, used)
        steps = (steps + [step]).suffix(3 * reach)
        while let first = hits.first, next - first.frame >= max(reach, flash) {
            if isCut(first) { cuts.append(first.frame) }
            hits.removeFirst()
        }
    }

    /// A Cut with something in between has no single step that stands out: one picture that is a mixture of both Shots, as
    /// a change of the frame rate leaves it, or one or two that are black or white. So the pictures on both sides are
    /// compared.
    private mutating func look(across picture: SmallPicture, _ isBlank: Bool, _ step: Step, _ used: Double) {
        let (before, between, frame, spread, change): (SmallPicture, Int, Int, Double, Double)
        if let gap {
            // One of these pictures may be stored `reach` times.
            guard !isBlank, gap.length <= 2 * reach else { return }
            (before, between, frame, spread) = (gap.before, gap.length, next, 1 + Double(gap.length) / 2)
            change = picture.change(from: before) / used
            // A small step is no way out of a gap. Then the new Shot itself began dark or white, and the hit there is exact.
            guard step.change >= change / 2 else { return }
        } else {
            guard let lastButOne, let first = steps.last?.change else { return }
            // What lies between two pictures is as far from both together as they are from each other. If the first step is
            // nearly all of it, there is no mixture. A soft transition over two pictures or more goes on just as strongly
            // before or after, so what is nearby counts for both steps and a little more.
            change = picture.change(from: lastButOne) / used
            guard first + step.change <= 1.15 * change, first <= 0.85 * (first + step.change) else { return }
            (before, between, frame, spread) = (lastButOne, 1, 2 * first > change ? next - 1 : next, 2.5)
        }
        guard change * sensitivity >= 6 else { return }
        let inside = hits.firstIndex { $0.frame >= next - between } ?? hits.endIndex
        // A mixture may still leave one step that is strong enough, and that one is exact.
        if gap == nil, hits[inside...].contains(where: isCut) { return }
        let likeness = picture.likeness(to: before)
        guard likeness < 0.75 else { return }
        var hit = Hit(
            frame: frame, end: next, step: Step(change: change, likeness: likeness), around: Step(change: 0, likeness: 1), spread: spread,
            before: before, isFlash: picture.isBlack || picture.isWashedOut(from: before)
        )
        steps.dropLast(between).suffix(reach).forEach { hit.see($0) }
        hits.replaceSubrange(inside..., with: [hit])
        if picture.isBlack { blackFrom = min(blackFrom ?? frame, frame) }
    }

    /// Edges of two different pictures lie in the same place by chance, if there are only a few long ones. The more they
    /// do, the more the hit has to stand out.
    private func isCut(_ hit: Hit) -> Bool { hit.weight * sensitivity >= 1.6 + 10 * max(hit.step.likeness - 0.4, 0) }

    /// Before this frame nothing changes any more: every hit there is decided, and black has ended. The last picture may
    /// turn out to be a mixture.
    var settled: Int { min(hits.first?.frame ?? next, blackFrom ?? next, next - 1) }
    var settledCuts: [Int] { cuts.filter { $0 < settled } }

    /// The Cuts, if no more pictures come. Black up to the end belongs to the Shot before it.
    var result: [Int] {
        (cuts + hits.filter(isCut).map(\.frame)).filter { $0 < blackFrom ?? .max }
    }
}

/// The bars that were there all the time lately, for half a second to a whole one. So a scene that is dark at both sides for a
/// moment has none.
private struct BarMemory: Codable, Equatable {
    /// So many pictures are half a second.
    let length: Int
    private(set) var narrowest = SmallPicture.Bars.all
    /// Since the last full half second.
    private var coming = SmallPicture.Bars.all
    private var count = 0

    init(length: Int) { self.length = length }

    mutating func see(_ bars: SmallPicture.Bars) {
        (narrowest, coming, count) = (narrowest.common(with: bars), coming.common(with: bars), count + 1)
        if count >= length { (narrowest, coming, count) = (coming, .all, 0) }
    }
}
