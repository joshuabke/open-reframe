// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

extension Export {
    /// The film of a Project as it is now. The search for Cuts has to be over, or its end would be missing.
    public init(_ source: Source, _ project: Project, size: Size, codec: Codec) throws {
        guard project.shots.found == project.range else { throw ExportError.invalidShots }
        try self.init(
            source, shots: project.shots.map { Shot(frames: $0.frames, framing: $0.framing) },
            targetRatio: project.targetRatio.value, vmax: project.highestSpeed, size: size, codec: codec
        )
    }
}

extension Project {
    /// The finished film, before it is made.
    public struct Film: Equatable, Sendable {
        public let width: Int
        public let height: Int
        /// Otherwise it becomes HEVC, whatever was asked for.
        public let fitsH264: Bool
    }

    public func film(_ size: Export.Size) -> Film {
        let (width, height) = Export.pixels(source, targetRatio.value, size)
        return Film(width: width, height: height, fitsH264: Export.fitsH264(width, height, timeline.rate))
    }

    /// Pixels of the Source across the smallest Crop of a Shot, or across one end of a Movement. Fewer than the film has
    /// across make it soft.
    public func pixelsAcross(_ shot: Shot, at end: Framing.End? = nil) -> Int {
        let formula = formula, ends = shot.ends(with: formula)
        let width = switch end {
        case .start?: ends.start.w
        case .end?: ends.end.w
        case nil: min(ends.start.w, ends.end.w)
        }
        return 2 * Int((Double(film(.maximum).width) * width / formula.w / 2).rounded())
    }
}
