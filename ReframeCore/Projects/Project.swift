// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// One Source with its Range, Shots and settings, as stored in `project.json`.
public struct Project: Equatable, Sendable {
    /// Goes up when a field is added. A field never changes its meaning, a new meaning gets a new name: so an older
    /// version can open the file, and what it does not know survives.
    public static let formatVersion = 4

    public enum State: String, Codable, Sendable {
        /// The user picks the Range first. Every new Project begins like this.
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
    /// Together with what is not searched yet they always cover the whole Range.
    public internal(set) var shots: ShotList
    /// The part of the Range with a finished search for Cuts. The Shots in it may have been edited, so no Cut is added
    /// there any more. It grows with the search and may end a little before the last Shot that was found: whether there
    /// is a Cut in the last frames is only certain a few frames later.
    private var searched: Range<Int>?
    /// More of them, behind that one: from a search in another Range, until the new search gets there.
    private var searchedAhead: [Range<Int>] = []
    /// What another version stored.
    var unknown: [String: JSONValue] = [:]

    init(name: String, fileExtension: String, source: SourceFacts, timeline: Timeline, targetRatio: TargetRatio) {
        self.name = name
        self.fileExtension = fileExtension
        self.source = source
        self.timeline = timeline
        self.targetRatio = targetRatio
        state = .waitingForRange
        shots = ShotList(unsearched: 0 ..< timeline.length)
    }

    /// The Range. It follows from the Shots, so the two cannot disagree.
    public var range: Range<Int> { shots.range }

    /// The end of this Shot is not found yet: it is the last one, and more of the Range is to be searched.
    public func isOpen(_ shot: Range<Int>) -> Bool { state != .ready && shot.upperBound == shots.found.upperBound }

    /// The Shots that can be compared with each other, and the one that starts at this frame in any case. One that is still open is
    /// not among them: it would be another one by the time the user has picked it. So this also changes when the search is
    /// over, although the frames of all Shots may be the same as before.
    public func comparable(to start: Int? = nil) -> [Range<Int>] {
        shots.map(\.frames).filter { $0.lowerBound == start || !isOpen($0) }
    }

    /// The stored Crops are shares of the largest one. So another target ratio keeps centre and zoom of all of them.
    public var formula: CropFormula {
        CropFormula(sourceRatio: source.aspectRatio, targetRatio: targetRatio.value, rate: timeline.rate, vmax: highestSpeed)
    }

    /// What is seen in a frame of the Range.
    public func crop(at frame: Int) -> Crop {
        let shot = shots.look(at: frame)
        return shot.crop(at: min(max(frame, shot.start), shot.end - 1), with: formula)
    }

    /// Picks the Range and starts the search for Cuts, or starts it again after it failed. Shots that are still in the
    /// Range stay as they are. Frames outside the Timeline do not count.
    public mutating func startSearch(in part: Range<Int>) {
        let part = part.clamped(to: 0 ..< timeline.length)
        guard !part.isEmpty, part != range || state != .ready else { return }
        parts = parts.map { $0.clamped(to: part) }.filter { !$0.isEmpty }
        shots = shots.fitted(to: part)
        state = .searchingForCuts
    }

    /// Takes over what the search has found so far. The same or less a second time changes nothing, and neither does what
    /// was found in another Range. With an open `ProjectEditor` this goes through its function of the same name.
    public mutating func add(_ news: FoundShots) { _ = adding(news) }

    /// - Parameter cuts: the first frame of every new Shot in the whole Range.
    public mutating func finishSearch(cuts: [Int]) { _ = finishing(cuts: cuts) }

    mutating func finishing(cuts: [Int]) -> (ShotList) -> ShotList {
        defer { state = .ready }
        return adding(FoundShots(range: range, cuts: cuts, settled: range.upperBound, done: range.count))
    }

    /// - Returns: what has to happen to every other list of these Shots.
    mutating func adding(_ news: FoundShots) -> (ShotList) -> ShotList {
        guard news.range == range else { return { $0 } }
        // A Cut the user has removed does not come back.
        let cuts = news.cuts.filter { cut in !parts.contains { $0.lowerBound < cut && cut < $0.upperBound } }.sorted()
        let change = { (shots: ShotList) in shots.adding(cuts, upTo: news.range.lowerBound + news.done, settled: news.settled) }
        shots = change(shots)
        // In front of a Shot from an earlier search the last frame stays open, and so does a Cut there.
        var (front, ahead) = (range.lowerBound ..< max(range.lowerBound, min(news.settled, shots.found.upperBound)), parts)
        while let next = ahead.first, next.lowerBound < front.upperBound || next.lowerBound == front.lowerBound {
            front = front.lowerBound ..< max(front.upperBound, next.upperBound)
            ahead.removeFirst()
        }
        parts = (front.isEmpty ? [] : [front]) + ahead
        return change
    }

    private var parts: [Range<Int>] {
        get { (searched.map { [$0] } ?? []) + searchedAhead }
        set { (searched, searchedAhead) = (newValue.first, Array(newValue.dropFirst())) }
    }

    public mutating func failSearch() { state = .failed }
}

extension Project: Codable {
    enum CodingKeys: String, CodingKey {
        case version, name, fileExtension, source, timeline, targetRatio, highestSpeed, state, shots, searched, searchedAhead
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
        searchedAhead = try values.decodeIfPresent([Range<Int>].self, forKey: .searchedAhead) ?? []
        shots = state == .ready ? shots.allFound() : shots.marked(searched: parts)

        let isSafe = !fileExtension.isEmpty && fileExtension.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let hasPicture = [source.width, source.height, source.pixelWidth, source.pixelHeight].allSatisfy((1 ... 1_000_000).contains)
        guard isSafe, hasPicture, highestSpeed > 0, shots.range.upperBound <= timeline.length,
              parts.allSatisfy({ $0.clamped(to: shots.range) == $0 }), zip(parts, parts.dropFirst()).allSatisfy({ $0.upperBound <= $1.lowerBound }) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "values that do not fit together"))
        }
    }
}
