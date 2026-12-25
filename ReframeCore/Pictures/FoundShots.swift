// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// What a pass has found up to the end of a finished piece.
public struct FoundShots: Equatable, Sendable {
    /// Of the whole pass.
    public let range: Range<Int>
    /// The first frame of every new Shot, as far as that is certain.
    public let cuts: [Int]
    /// No Cut before this frame can still be found. The last frames of a piece need those that follow, and black needs
    /// its end.
    let settled: Int
    /// Frames of the Range that are finished.
    public let done: Int

    init(range: Range<Int>, cuts: [Int], settled: Int, done: Int) {
        (self.range, self.cuts, self.settled, self.done) = (range, cuts, settled, done)
    }

    init(_ state: PieceState) {
        let isWhole = state.next == state.plan.end
        range = state.plan.range
        cuts = isWhole ? state.search.result : state.search.settledCuts
        settled = isWhole ? state.next : state.search.settled
        done = state.next - state.plan.first
    }
}
