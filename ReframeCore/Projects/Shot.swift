// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// How the Crop of a Shot is found. Every Mode keeps its own Framing, so changing the Mode loses nothing.
public enum Mode: String, Codable, CaseIterable, Sendable { case manual, autoframe, movement }

/// Frames `start` to `end` (exclusive) between two Cuts. Only a `ShotList` changes a Shot.
public struct Shot: Equatable, Sendable, Identifiable {
    public internal(set) var start: Int
    public internal(set) var end: Int
    public internal(set) var mode = Mode.manual
    var framings = Framings()
    /// Of the suggestion, 0 to 1. Nil as long as there was none.
    public internal(set) var confidence: Double?
    /// Why the Confidence is not higher, the strongest reason first.
    public internal(set) var doubts: [Doubt] = []
    public internal(set) var isMovementPossible = false
    /// What Autoframe looked at here the last time. Nil as long as it never had a suggestion.
    public internal(set) var attention: Attention?
    /// The user has chosen that for this Shot alone, so a run for several keeps it. Back to the centre ends it.
    var isAttentionOwn = false
    /// The Framing for Movement is a suggestion and not the work of the user, so the next suggestion may replace it.
    var isMovementSuggested = false
    /// Changed one by one. "All Shots" and suggestions for all leave this Shot alone.
    public internal(set) var isChangedByHand = false
    /// The Group the user has put it in, or `noGroup`. Nil as long as its look decides. It stays with the frames of the Shot
    /// when Cuts change, and it says nothing about the Crop.
    var group: Int?
    /// The user has taken it out of its Group, and no other one gets it by itself.
    static let noGroup = 0
    /// No Shot yet, but frames the search for Cuts has not reached. The Framing is that of the Shots it will find there.
    var isUnsearched = false
    /// What another version stored here. It moves with the Shot.
    var unknown: [String: JSONValue] = [:]

    struct Framings: Codable, Equatable {
        var manual = Framing.centred
        var autoframe: Framing?
        var movement: Framing?

        subscript(mode: Mode) -> Framing? {
            switch mode {
            case .manual: manual
            case .autoframe: autoframe
            case .movement: movement
            }
        }
    }

    /// Manual, with the largest Crop in the centre.
    init(_ frames: Range<Int>) { (start, end) = (frames.lowerBound, frames.upperBound) }

    /// No two Shots of a list start at the same frame.
    public var id: Int { start }
    public var frames: Range<Int> { start ..< end }
    public var count: Int { end - start }

    /// The Framing of the active Mode.
    public var framing: Framing { framings[mode] ?? framings.manual }

    /// The Framing a Mode keeps, nil if the Shot never had that Mode.
    public func framing(in mode: Mode) -> Framing? { framings[mode] }

    /// The Crop in one frame of the Timeline.
    public func crop(at frame: Int, with formula: CropFormula) -> Crop {
        formula.crop(framing, at: frame, in: frames)
    }

    /// The Crop of its picture in the overview, which is the middle frame.
    public func cropOfPicture(with formula: CropFormula) -> Crop { crop(at: start + count / 2, with: formula) }

    /// Nobody sees a difference: the same Crop in the same Mode, with the same "?" and the same choice for Autoframe.
    func looks(like other: Shot) -> Bool {
        (frames, mode, framing, isChangedByHand, isUnsure) == (other.frames, other.mode, other.framing, other.isChangedByHand, other.isUnsure)
            && (!isUnsure || doubts == other.doubts) && (mode != .autoframe || attention == other.attention)
    }

    /// The same in everything but the Group, which has nothing to do with the Crop.
    public func isFramed(like other: Shot) -> Bool {
        var same = self
        same.group = other.group
        return same == other
    }

    /// Gives a Mode its Framing and makes it the active one.
    /// - Parameter unknown: what another version stored with this Framing.
    mutating func set(_ framing: Framing, in mode: Mode, unknown rest: JSONValue?) {
        var framing = framing
        // Only a Movement has two ends, and a time to get from one to the other.
        if mode != .movement { framing = Framing(path: CropPath(still: framing.path.start), zoom: framing.zoom) }
        switch mode {
        case .manual: framings.manual = framing
        case .autoframe: framings.autoframe = framing
        case .movement: (framings.movement, isMovementSuggested) = (framing, false)
        }
        setUnknown(rest, in: mode)
        self.mode = mode
    }

    private mutating func setUnknown(_ rest: JSONValue?, in mode: Mode) {
        var stored = unknown[CodingKeys.framings.rawValue]?.members ?? [:]
        stored[mode.rawValue] = rest
        unknown[CodingKeys.framings.rawValue] = stored.isEmpty ? nil : .object(stored)
    }

    /// Autoframe with this Crop. The ends of a Movement wait in their Mode, which stays off. A Movement that the user has
    /// made stays, and so does the mark: what was changed by hand is still there in the other Modes.
    mutating func suggest(_ suggestion: Suggestion) {
        if framings.movement == nil || isMovementSuggested {
            framings.movement = suggestion.movement.map { Framing(path: $0) }
            isMovementSuggested = suggestion.movement != nil
            setUnknown(nil, in: .movement)
        }
        set(Framing(path: CropPath(still: suggestion.crop)), in: .autoframe, unknown: nil)
        (confidence, doubts, isMovementPossible) = (suggestion.confidence, suggestion.doubts, suggestion.movement != nil)
    }

    /// There is no Subject, so what an earlier suggestion said is not true here. Mode and Crop stay, and so does a suggested
    /// Movement that the user has switched on: it is the Crop he sees.
    mutating func forgetSuggestion(_ attention: Attention) {
        if framings.autoframe != nil { self.attention = attention }
        (confidence, doubts) = (nil, [])
        forgetMovement()
    }

    /// The ends of a suggested Movement belong to the frames that Autoframe has seen, and now there are others.
    mutating func forgetMovement() {
        guard mode != .movement else { return }
        isMovementPossible = false
        guard isMovementSuggested else { return }
        (framings.movement, isMovementSuggested) = (nil, false)
        setUnknown(nil, in: .movement)
    }

    func unknown(in mode: Mode) -> JSONValue? { unknown[CodingKeys.framings.rawValue]?.members?[mode.rawValue] }
}

extension Framing {
    /// The largest Crop in the centre, whatever the target ratio is.
    public static let centred = Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))

    /// The formula divides by zoom and size, and a file cannot hold what is not finite.
    var isValid: Bool {
        zoom > 0 && path.start.s > 0 && path.end.s > 0
            && [zoom, path.start.cx, path.start.cy, path.start.s, path.end.cx, path.end.cy, path.end.s].allSatisfy(\.isFinite)
    }
}

extension Shot: Codable {
    enum CodingKeys: String, CodingKey {
        case start, end, mode, framings, confidence, doubts
        case isMovementPossible = "movementPossible"
        case isMovementSuggested = "movementSuggested"
        case isChangedByHand = "changedByHand"
        case isUnsearched = "unsearched"
        case isAttentionOwn = "ownAttention"
        case attention, group
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        start = try values.decode(Int.self, forKey: .start)
        end = try values.decode(Int.self, forKey: .end)
        mode = try values.decode(Mode.self, forKey: .mode)
        framings = try values.decode(Framings.self, forKey: .framings)
        confidence = try values.decodeIfPresent(Double.self, forKey: .confidence)
        doubts = try values.decodeIfPresent([Doubt].self, forKey: .doubts) ?? []
        isMovementPossible = try values.decode(Bool.self, forKey: .isMovementPossible)
        isMovementSuggested = try values.decodeIfPresent(Bool.self, forKey: .isMovementSuggested) ?? false
        isChangedByHand = try values.decode(Bool.self, forKey: .isChangedByHand)
        isUnsearched = try values.decodeIfPresent(Bool.self, forKey: .isUnsearched) ?? false
        // Before there was a choice, people came first.
        attention = try values.decodeIfPresent(Attention.self, forKey: .attention) ?? (confidence == nil ? nil : .people)
        isAttentionOwn = try values.decodeIfPresent(Bool.self, forKey: .isAttentionOwn) ?? false
        group = try values.decodeIfPresent(Int.self, forKey: .group)
        guard framings[mode] != nil, Mode.allCases.allSatisfy({ framings[$0]?.isValid ?? true }) else {
            throw DecodingError.dataCorruptedError(forKey: .framings, in: values, debugDescription: "no Crop for this Mode")
        }
    }
}
