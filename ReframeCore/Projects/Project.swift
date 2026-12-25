// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// One Source with its Range, Shots and settings, as stored in `project.json`.
public struct Project: Equatable, Sendable {
    /// Goes up when a field is added. A field never changes its meaning, a new meaning gets a new name: so an older
    /// version can open the file, and what it does not know survives.
    public static let formatVersion = 2

    public enum State: String, Codable, Sendable {
        /// A long Source: the user picks the Range first.
        case waitingForRange
        case searchingForCuts
        case ready
        case failed
    }

    /// The Timeline of the Source, without its pictures. The rate is chosen once: `Source(url:rate:)` gets it from here.
    public struct Timeline: Codable, Equatable, Sendable {
        public var rate: FrameRate
        public var isConstant: Bool
        public var length: Int
        public var zero: MediaTime
    }

    private(set) var version = Self.formatVersion
    /// The user's file name. Only for display, never part of a path, never in the log.
    public var name: String
    /// Of the app's copy, `source.<fileExtension>`.
    let fileExtension: String
    public let source: SourceFacts
    public let timeline: Timeline
    public var targetRatio: TargetRatio
    /// In widths of the Crop per second, `vmax` in the Crop formula.
    public internal(set) var highestSpeed = 0.5
    public internal(set) var state: State
    /// They always cover the whole Range, so before the search for Cuts it is one Shot.
    public internal(set) var shots: ShotList
    /// The part of the Range with a finished search for Cuts. The Shots in it may have been edited.
    private var searched: Range<Int>?
    /// What another version stored.
    var unknown: [String: JSONValue] = [:]

    /// A longer Source waits until the user picks the Range.
    static let longestWithoutRange = 5 * 60

    init(name: String, fileExtension: String, source: SourceFacts, timeline: Timeline, targetRatio: TargetRatio) {
        self.name = name
        self.fileExtension = fileExtension
        self.source = source
        self.timeline = timeline
        self.targetRatio = targetRatio
        let isLong = timeline.length * Int(timeline.rate.denominator) > Self.longestWithoutRange * Int(timeline.rate.numerator)
        state = isLong ? .waitingForRange : .searchingForCuts
        shots = ShotList(range: 0 ..< timeline.length, cuts: [])
    }

    /// The Range. It follows from the Shots, so the two cannot disagree.
    public var range: Range<Int> { shots.range }

    /// The stored Crops are shares of the largest one. So another target ratio keeps centre and zoom of all of them.
    public var formula: CropFormula {
        CropFormula(sourceRatio: source.aspectRatio, targetRatio: targetRatio.value, rate: timeline.rate, vmax: highestSpeed)
    }

    /// What is seen in a frame of the Range.
    public func crop(at frame: Int) -> Crop {
        let shot = shots[shots.index(at: frame) ?? (frame < range.lowerBound ? 0 : shots.count - 1)]
        return shot.crop(at: min(max(frame, shot.start), shot.end - 1), with: formula)
    }

    /// Picks the Range and starts the search for Cuts, or starts it again after it failed. Shots that are still in the
    /// Range stay as they are. Frames outside the Timeline do not count.
    public mutating func startSearch(in part: Range<Int>) {
        let part = part.clamped(to: 0 ..< timeline.length)
        guard !part.isEmpty, part != range || state != .ready else { return }
        let kept = searched.map { $0.clamped(to: part) }.flatMap { $0.isEmpty ? nil : $0 }
        shots = shots.fitted(to: part, keeping: kept, cuts: kept.map { [$0.lowerBound, $0.upperBound] } ?? [])
        searched = kept
        state = .searchingForCuts
    }

    /// - Parameter cuts: the first frame of every new Shot in the whole Range.
    public mutating func finishSearch(cuts: [Int]) {
        shots = shots.fitted(to: range, keeping: searched, cuts: cuts)
        searched = range
        state = .ready
    }

    public mutating func failSearch() { state = .failed }
}

extension Project: Codable {
    enum CodingKeys: String, CodingKey {
        case version, name, fileExtension, source, timeline, targetRatio, highestSpeed, state, shots, searched
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = max(try values.decode(Int.self, forKey: .version), Self.formatVersion)
        name = try values.decode(String.self, forKey: .name)
        fileExtension = try values.decode(String.self, forKey: .fileExtension)
        source = try values.decode(SourceFacts.self, forKey: .source)
        timeline = try values.decode(Timeline.self, forKey: .timeline)
        targetRatio = try values.decode(TargetRatio.self, forKey: .targetRatio)
        highestSpeed = try values.decode(Double.self, forKey: .highestSpeed)
        state = try values.decode(State.self, forKey: .state)
        shots = try values.decode(ShotList.self, forKey: .shots)
        searched = try values.decodeIfPresent(Range<Int>.self, forKey: .searched)

        let isSafe = !fileExtension.isEmpty && fileExtension.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let hasPicture = [source.width, source.height, source.pixelWidth, source.pixelHeight].allSatisfy((1 ... 1_000_000).contains)
        guard isSafe, hasPicture, highestSpeed > 0, shots.range.upperBound <= timeline.length,
              searched.map({ $0.clamped(to: shots.range) == $0 }) ?? true else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "values that do not fit together"))
        }
    }
}
