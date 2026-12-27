// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import os

private let logger = Logger(subsystem: "ReframeCore", category: "Autoframe")

/// What Autoframe looks at to choose the Crop. Stored as text, so one from a newer version does no harm.
public struct Attention: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Whatever moves in front of the camera, a person or not. Nobody looks for faces.
    public static let movement = Attention(rawValue: "movement")
    /// Faces first, then people without a face, and only without anybody what moves.
    public static let people = Attention(rawValue: "people")
}

/// Finds a still Crop for each Shot, from the Proxy. It changes nothing itself:
///
///     let start = project.shots
///     let found = try await Autoframe(project, proxy: folder.proxy, attention: .movement).run(start.forAutoframe) { … }
///     editor.suggest(found, since: start)
///
/// Shots without a Subject are listed in `withoutSubject`. They keep their Mode and their Crop.
///
/// A cancelled run throws before it gives back anything, so the Project stays as it is. Another target ratio needs another
/// run.
public struct Autoframe: Sendable {
    let proxy: URL
    let range: Range<Int>
    let formula: CropFormula
    let sourceRatio: Double
    let attention: Attention

    /// - Parameter proxy: the folder with the finished Proxy of this Project.
    public init(_ project: Project, proxy: URL, attention: Attention = .movement) {
        self.init(proxy: proxy, range: project.range, formula: project.formula, sourceRatio: project.source.aspectRatio, attention: attention)
    }

    /// - Parameter range: of the Proxy.
    public init(proxy: URL, range: Range<Int>, formula: CropFormula, sourceRatio: Double, attention: Attention = .movement) {
        (self.proxy, self.range, self.formula, self.sourceRatio, self.attention) = (proxy, range, formula, sourceRatio, attention)
    }

    /// - Parameter shots: their frames.
    /// - Parameter own: what to look at in some of them instead.
    /// - Parameter progress: gets the number of Shots that are done, after every Shot.
    public func run(_ shots: [Range<Int>], own: [Range<Int>: Attention] = [:], progress: @Sendable (Int) -> Void = { _ in }) async throws -> AutoframeResult {
        var pictures = ProxyPictures(proxy: proxy, range: range, rate: formula.rate)
        let study = PictureStudy()
        let start = ContinuousClock.now
        var found = AutoframeResult(attention: attention, own: own)
        for (index, shot) in shots.enumerated() {
            if let choice = try await look(at: shot, for: found.attention(in: shot), in: &pictures, study).result() {
                found.suggestions.append(Suggestion(
                    shot: shot, crop: choice.crop, confidence: choice.confidence, doubts: choice.doubts, movement: choice.movement
                ))
            } else {
                found.withoutSubject.append(shot)
            }
            progress(index + 1)
        }
        try Task.checkCancellation()
        let (all, time) = ((ContinuousClock.now - start).inSeconds, await study.time)
        let looked = shots.reduce(0) { $0 + Self.samples(of: $1, formula.rate).count }
        logger.notice("""
        \(shots.count) shots, \(looked) pictures, \(attention.rawValue, privacy: .public): \(all, format: .fixed(precision: 1)) s, \
        of these faces and people \(time.people.inSeconds, format: .fixed(precision: 1)) s, movement \(time.movement.inSeconds, format: .fixed(precision: 1)) s
        """)
        return found
    }

    /// Both ends of a Movement that follows the Subject, or whatever else moves in this Shot. Nil if none makes sense.
    /// - Parameter shot: its frames.
    public func movement(in shot: Range<Int>) async throws -> CropPath? {
        var pictures = ProxyPictures(proxy: proxy, range: range, rate: formula.rate)
        let path = try await look(at: shot, for: attention, in: &pictures, PictureStudy()).movement()
        try Task.checkCancellation()
        return path
    }

    private func look(at shot: Range<Int>, for attention: Attention, in pictures: inout ProxyPictures, _ study: PictureStudy) async throws -> CropChoice {
        precondition(!shot.isEmpty && shot.clamped(to: range) == shot)
        var sightings: [Sighting] = []
        let samples = Self.samples(of: shot, formula.rate), near = Self.near(samples, formula.rate)
        try await pictures.visit((samples + near).sorted()) { number, frame, turn in
            if near.contains(number) {
                try await study.prepare(frame, turn: turn)
            } else {
                sightings.append(try await study.sight(frame, number: number - shot.lowerBound, turn: turn, attention))
            }
        }
        return CropChoice(formula: formula, sourceRatio: sourceRatio, count: shot.count, sightings: sightings)
    }

    /// Three frames a second, at least three, with the first and the last one.
    static func samples(of shot: Range<Int>, _ rate: FrameRate) -> [Int] {
        let count = min(shot.count, max(3, Int((3 * Double(shot.count) / rate.framesPerSecond).rounded(.up)) + 1))
        guard count > 1 else { return [shot.lowerBound] }
        return (0 ..< count).map { shot.lowerBound + $0 * (shot.count - 1) / (count - 1) }
    }

    /// The frame a twenty-fifth of a second before each of them, if there is one in between.
    static func near(_ samples: [Int], _ rate: FrameRate) -> Set<Int> {
        let gap = max(1, Int((rate.framesPerSecond / 25).rounded()))
        return Set(zip(samples, samples.dropFirst()).compactMap { $1 - gap > $0 ? $1 - gap : nil })
    }
}

extension Duration {
    fileprivate var inSeconds: Double { self / .seconds(1) }
}
