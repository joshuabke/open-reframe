// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Finds a still Crop for each Shot, from the Proxy. It changes nothing itself:
///
///     let start = project.shots
///     let found = try await Autoframe(project, proxy: folder.proxy).run(start.forAutoframe) { … }
///     editor.edit { $0.withSuggestions(found, since: start) }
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

    /// - Parameter proxy: the folder with the finished Proxy of this Project.
    public init(_ project: Project, proxy: URL) {
        self.init(proxy: proxy, range: project.range, formula: project.formula, sourceRatio: project.source.aspectRatio)
    }

    /// - Parameter range: of the Proxy.
    public init(proxy: URL, range: Range<Int>, formula: CropFormula, sourceRatio: Double) {
        (self.proxy, self.range, self.formula, self.sourceRatio) = (proxy, range, formula, sourceRatio)
    }

    /// - Parameter shots: their frames.
    /// - Parameter progress: gets the number of Shots that are done, after every Shot.
    public func run(_ shots: [Range<Int>], progress: @Sendable (Int) -> Void = { _ in }) async throws -> AutoframeResult {
        var pictures = ProxyPictures(proxy: proxy, range: range, rate: formula.rate)
        let study = PictureStudy()
        var found = AutoframeResult()
        for (index, shot) in shots.enumerated() {
            if let choice = try await look(at: shot, in: &pictures, study).result() {
                found.suggestions.append(Suggestion(
                    shot: shot, crop: choice.crop, confidence: choice.confidence, doubts: choice.doubts, movement: choice.movement
                ))
            } else {
                found.withoutSubject.append(shot)
            }
            progress(index + 1)
        }
        try Task.checkCancellation()
        return found
    }

    /// Both ends of a Movement that follows the Subject, or whatever else moves in this Shot. Nil if none makes sense.
    /// - Parameter shot: its frames.
    public func movement(in shot: Range<Int>) async throws -> CropPath? {
        var pictures = ProxyPictures(proxy: proxy, range: range, rate: formula.rate)
        let path = try await look(at: shot, in: &pictures, PictureStudy()).movement()
        try Task.checkCancellation()
        return path
    }

    private func look(at shot: Range<Int>, in pictures: inout ProxyPictures, _ study: PictureStudy) async throws -> CropChoice {
        precondition(!shot.isEmpty && shot.clamped(to: range) == shot)
        var sightings: [Sighting] = []
        try await pictures.visit(Self.samples(of: shot, formula.rate)) { number, frame, turn in
            sightings.append(try await study.sight(frame, number: number - shot.lowerBound, turn: turn))
        }
        return CropChoice(formula: formula, sourceRatio: sourceRatio, count: shot.count, sightings: sightings)
    }

    /// Three frames a second, at least three, with the first and the last one.
    static func samples(of shot: Range<Int>, _ rate: FrameRate) -> [Int] {
        let count = min(shot.count, max(3, Int((3 * Double(shot.count) / rate.framesPerSecond).rounded(.up)) + 1))
        guard count > 1 else { return [shot.lowerBound] }
        return (0 ..< count).map { shot.lowerBound + $0 * (shot.count - 1) / (count - 1) }
    }
}
