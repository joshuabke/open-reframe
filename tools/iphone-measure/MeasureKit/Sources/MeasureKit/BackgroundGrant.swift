// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Permission to go on in the background.
public protocol BackgroundTime: Sendable {
    /// The system, or somebody in the Dynamic Island, has ended it.
    var isExpired: Bool { get }
    /// The system ends tasks that show no progress.
    func report(_ done: Double, of total: Double)
    /// What the Dynamic Island says.
    func say(_ title: String, _ subtitle: String)
    func finish() async
}

/// One way to be allowed to go on in the background.
public struct Offer<Time: Sendable>: Sendable {
    let name: String
    let start: @MainActor @Sendable () async throws -> Time

    public init(_ name: String, start: @escaping @MainActor @Sendable () async throws -> Time) {
        self.name = name
        self.start = start
    }
}

public struct Grant<Time: Sendable>: Sendable {
    public var time: Time?
    public var lines: [String] = []
    public var failures: [String] = []
    public var leftTooEarly = false

    public init(time: Time? = nil, lines: [String] = []) { (self.time, self.lines) = (time, lines) }
}

/// Takes the first offer the system grants. It only grants them to an app on screen: whoever left before that gets no
/// refusal in the report that says nothing about the iPhone, but `leftTooEarly`.
@MainActor
public func firstGrant<Time>(of offers: [Offer<Time>], phase: AppPhase) async -> Grant<Time> {
    var grant = Grant<Time>()
    for offer in offers where grant.time == nil && !phase.isInBackground {
        do {
            grant.time = try await offer.start()
            grant.lines.append("\(offer.name): läuft")
        } catch { grant.failures.append("\(offer.name): \(describe(error))") }
    }
    grant.leftTooEarly = grant.time == nil && phase.isInBackground
    return grant
}
