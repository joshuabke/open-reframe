// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// What Autoframe found for one Shot. Nothing changes until it is given to `ShotList.withSuggestions`.
public struct Suggestion: Equatable, Sendable {
    public var shot: Range<Int>
    /// One still Crop for the whole Shot. It is always the largest one: nothing zooms in by itself.
    public var crop: KeyCrop
    /// 0 to 1.
    public var confidence: Double
    /// Why the Confidence is not higher, the strongest reason first.
    public var doubts: [Doubt]
    /// Both ends of a Movement that would follow the subject, if one makes sense. It is never switched on by itself.
    public var movement: CropPath?

    /// Below this Confidence the app marks a Shot with a "?".
    public static let unsureBelow = 0.5
}

/// What a run of Autoframe gives back.
public struct AutoframeResult: Equatable, Sendable {
    /// What it looked at.
    public var attention = Attention.movement
    /// Shots with a choice of their own, see `ShotList.ownAttention`.
    public var own: [Range<Int>: Attention] = [:]
    public var suggestions: [Suggestion] = []
    /// Nothing moves, and nobody is there or nobody was asked for. These Shots keep their Mode and their Crop, and the app
    /// tells how many there are.
    public var withoutSubject: [Range<Int>] = []

    func attention(in shot: Range<Int>) -> Attention { own[shot] ?? attention }
}

/// A reason for a low Confidence. Stored as text, so one from a newer version does no harm.
public struct Doubt: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Two subjects, and only one fits into the Crop.
    public static let onlyOneFits = Doubt(rawValue: "onlyOneFits")
    /// The subject does not stay inside a still Crop.
    public static let subjectLeaves = Doubt(rawValue: "subjectLeaves")
    /// The subject was seen in a small part of the Shot only.
    public static let seldomSeen = Doubt(rawValue: "seldomSeen")
    public static let cameraMoves = Doubt(rawValue: "cameraMoves")
}

extension Shot {
    /// There is a suggestion that is still true: a later one may have found no Subject.
    public var hasSuggestion: Bool { framing(in: .autoframe) != nil && confidence != nil }

    /// Autoframe is on and was not sure: the "?" on the Shot.
    public var isUnsure: Bool { mode == .autoframe && (confidence ?? 1) < Suggestion.unsureBelow }
}
