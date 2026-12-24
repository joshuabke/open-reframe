// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import MeasureSupport
import Synchronization

/// What one measurement did to the memory of the app.
struct MemoryUse: Sendable {
    var before: UInt64
    var peak: UInt64
    var lowestAvailable: UInt64

    /// The start is given too: if something is left over from the measurement before, it shows.
    var text: String {
        "Speicher \(megabytes(before)) bis \(megabytes(peak))"
            + (lowestAvailable > 0 ? ", mindestens \(megabytes(lowestAvailable)) frei" : "")
    }
}

/// Runs one measurement and watches the memory meanwhile.
func watchingMemory<T>(_ body: () async throws -> T) async rethrows -> (T, MemoryUse) {
    let meter = MemoryMeter()
    let before = meter.result.peak
    let sampling = Task.detached(priority: .high) { await meter.run() }
    defer { sampling.cancel() }
    let result = try await body()
    meter.sample()
    return (result, MemoryUse(before: before, peak: meter.result.peak, lowestAvailable: meter.result.lowestAvailable))
}

/// Coders give their memory back with a delay. Waited for before a measurement, so that it does not count what the one
/// before has left.
func letMemorySettle() async throws { try await Task.sleep(for: .seconds(1)) }

/// Samples the memory of the app every 20 ms and keeps the extremes.
private final class MemoryMeter: Sendable {
    struct Extremes: Sendable {
        var peak = MeasureFootprint()
        var lowestAvailable = MeasureAvailableMemory()
    }

    private let extremes = Mutex(Extremes())

    /// Runs until the task around it is cancelled.
    func run() async {
        while !Task.isCancelled {
            sample()
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    func sample() {
        let now = Extremes()
        extremes.withLock {
            $0.peak = max($0.peak, now.peak)
            $0.lowestAvailable = min($0.lowestAvailable, now.lowestAvailable)
        }
    }

    var result: Extremes { extremes.withLock { $0 } }
}

public func thermalWord(_ state: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState) -> String {
    switch state {
    case .nominal: "normal"
    case .fair: "leicht erhöht"
    case .serious: "hoch"
    case .critical: "kritisch"
    @unknown default: "unbekannt (\(state.rawValue))"
    }
}

/// Seconds since a moment, also while the app is suspended.
public struct Stopwatch: Sendable {
    private let start = ContinuousClock.now
    public init() {}
    public var seconds: Double { (ContinuousClock.now - start) / .seconds(1) }
}

public func number(_ value: Double, _ digits: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "de_DE")))
}

func megabytes(_ bytes: UInt64) -> String { "\(bytes / 1_000_000) MB" }

func minutes(_ seconds: Double) -> String {
    let whole = Int(seconds.rounded())
    return "\(whole / 60):" + (whole % 60 < 10 ? "0" : "") + "\(whole % 60) min"
}

func freeSpace(at url: URL) -> Int64? {
    #if os(iOS)
    (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
        .volumeAvailableCapacityForImportantUsage
    #else
    (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity.map(Int64.init)
    #endif
}
