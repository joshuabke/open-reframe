// Shotwise. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import MeasureSupport
import Synchronization

/// Samples the memory of the app every 20 ms and keeps the extremes.
final class MemoryMeter: Sendable {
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
