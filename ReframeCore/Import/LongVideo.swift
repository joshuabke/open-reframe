// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

extension Project {
    /// So long that the user is asked for the Range before the search for Cuts starts.
    public var isLong: Bool { timeline.rate.seconds(of: timeline.length) > Double(Self.longestWithoutRange) }
}
