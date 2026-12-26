// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
@_spi(Measuring) import ReframeCore
import Synchronization
import Testing
@testable import MeasureKit

/// Small and short. How fast it is counts only on an iPhone.
@Suite(.serialized) struct AwayTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "measure-\(UUID().uuidString)")
    static let source = ClipSpec(1280, 720, .hevc, bits: 10, .c420, megabits: 20)

    private func options(seconds: Double = 0.3) -> MeasureOptions {
        var options = MeasureOptions(workDirectory: folder.appending(path: "work"))
        (options.awaySources, options.awayFrames, options.awayRepeats) = ([Self.source], 12, 1)
        (options.awaySeconds, options.awayBudget, options.awayPatience, options.awayTick) = (seconds, .infinity, 2, 20)
        return options
    }

    @Test(arguments: AwayWay.Film.allCases) func theCPUDrawsWhatMetalDraws(_ film: AwayWay.Film) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        // 4:3, and large enough that the picture shrinks in both directions.
        for source in [Self.source, ClipSpec(2880, 2160, .hevc, bits: 10, .c420, megabits: 40)] {
            let clip = folder.appending(path: "clip.mov"), spec = film.spec(for: source)
            try await makeClip(source, frames: 2, at: clip)
            let facts = try await Source(url: clip).facts
            let reader = try await FrameReader(clip, format: source.pixelFormat), picture = try #require(try reader.next())
            let pool = try makePool(spec), expected = try makeBuffer(pool), result = try makeBuffer(pool)
            for frame in [0, 7] {
                let crop = film.crop(frame, of: source)
                try MetalScaler(facts, to: spec.pixelFormat, isQuick: false).draw(picture, crop, into: expected)
                try ProcessorScaler().draw(picture, crop, into: result)
                let distance = try PictureValues(result).distance(to: PictureValues(expected))
                // Where the sum is just between two codes, the last bit decides.
                let step = spec.bits == 8 ? 1 : 0.25
                #expect(distance.planes.allSatisfy { $0.largest <= step && $0.mean < step / 500 }, "\(distance.text)")
            }
        }
    }

    @Test func aPictureKeepsItsValuesInAFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let buffer = try makeBuffer(makePool(ClipSpec(64, 32, .hevc, bits: 10, .c420, megabits: 1))), url = folder.appending(path: "values")
        let other = try makeBuffer(makePool(ClipSpec(64, 32, .hevc, bits: 10, .c420, megabits: 1)))
        try Drawing().drawTestPicture(3, into: buffer)
        try Drawing().drawTestPicture(9, into: other)
        try PictureValues(buffer).write(to: url)
        #expect(try PictureValues(buffer).distance(to: PictureValues(contentsOf: url)).planes.allSatisfy { $0 == (0, 0) })
        #expect(try PictureValues(other).distance(to: PictureValues(contentsOf: url)).planes[0].mean > 1)
    }

    @Test func everyWayIsMeasuredInTheBackground() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ReportStore(directory: folder), phase = AppPhase(), time = FakeTime(), calls = Counter()
        let away = Away(options(), store: store, phase: phase, app: Away.App(
            requestTime: { Grant(time: time, lines: ["Aufgabe läuft"]) }, waitForTap: { calls.add("Tippen") },
            call: { if let text = $0 { calls.add(text); phase.left() } }))
        await runSteps(away.steps, store: store, phase: phase) { _ in }
        await away.finish(stay: 0)
        let report = try #require(store.report)
        #expect(report.steps.map(\.state) == Array(repeating: .done, count: 10), "\(report.text)")
        #expect(calls.all == [Away.goHome])
        for step in report.steps.dropFirst() {
            #expect(step.lines.contains { $0.hasPrefix("Hinten: ") }, "\(step)")
            #expect(!step.lines.contains { $0.hasPrefix("Vorn: ") })
            #expect(step.id.hasSuffix("decode") || step.lines.contains { $0.hasPrefix("Abstand zu Metal") })
        }
        #expect(time.said.last == "Fertig" && time.isFinished)
        #expect(time.progress == time.progress.sorted())
    }

    @Test func theRestGoesOnWhenTheSystemEndsTheTask() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ReportStore(directory: folder), phase = AppPhase(), first = FakeTime(), second = FakeTime(), given = Counter()
        let away = Away(options(), store: store, phase: phase, app: Away.App(
            requestTime: {
                given.add("Anfrage")
                return Grant(time: given.all.count == 1 ? first : second)
            }, waitForTap: {}, call: { if $0 != nil { phase.left() } }))
        first.onSay = { if $0 == "Messung 3 von 9" { first.expire(); phase.returned() } }
        await runSteps(away.steps, store: store, phase: phase) { _ in }
        let report = try #require(store.report)
        #expect(given.all.count == 2)
        #expect(report.steps[0].state == .failed)
        #expect(report.steps[0].failures.count == 1 && report.steps[0].failures[0].hasPrefix("Aufgabe beendet"))
        #expect(report.steps.dropFirst().allSatisfy { $0.state == .done }, "\(report.text)")
        #expect(report.steps[9].lines.contains { $0.hasPrefix("Hinten: ") })
    }

    @Test func whoComesBackTooEarlyIsAskedToLeaveAgainAndTheReportSaysWhereItRan() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ReportStore(directory: folder), phase = AppPhase(), time = FakeTime(), calls = Counter()
        let away = Away(options(), store: store, phase: phase, app: Away.App(
            requestTime: { Grant(time: time) }, waitForTap: {},
            call: { if let text = $0 { if calls.all.isEmpty { phase.left() }; calls.add(text) } }))
        time.onSay = { if $0 == "Messung 2 von 9" { phase.returned() } }
        await runSteps(away.steps, store: store, phase: phase) { _ in }
        let report = try #require(store.report)
        #expect(calls.all.last?.hasPrefix("Noch nicht fertig") == true)
        #expect(report.steps.allSatisfy { $0.state == .done })
        #expect(report.steps[9].lines.contains { $0.hasPrefix("Vorn: ") })
    }

    @Test func aRefusalAsksForATapAndIsInTheReport() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ReportStore(directory: folder), phase = AppPhase(), taps = Counter()
        let away = Away(options(seconds: 0.1), store: store, phase: phase, app: Away.App(
            requestTime: {
                var grant = Grant<any BackgroundTime>()
                grant.failures = ["ohne GPU: nein (Code 3)"]
                return grant
            }, waitForTap: { taps.add("x") }, call: { _ in }))
        await runSteps(away.steps, store: store, phase: phase) { _ in }
        let report = try #require(store.report)
        #expect(taps.all.count == 3)
        #expect(report.steps[0].failures.contains("ohne GPU: nein (Code 3)"))
        #expect(report.steps.dropFirst().allSatisfy { $0.state == .done && $0.lines.contains { $0.hasPrefix("Vorn: ") } })
    }
}

private final class FakeTime: BackgroundTime {
    private struct State {
        var isExpired = false, isFinished = false, said: [String] = [], progress: [Double] = []
        var onSay: (@Sendable (String) -> Void)?
    }
    private let state = Mutex(State())
    var isExpired: Bool { state.withLock { $0.isExpired } }
    var isFinished: Bool { state.withLock { $0.isFinished } }
    var said: [String] { state.withLock { $0.said } }
    var progress: [Double] { state.withLock { $0.progress } }
    var onSay: (@Sendable (String) -> Void)? {
        get { state.withLock { $0.onSay } }
        set { state.withLock { $0.onSay = newValue } }
    }
    func expire() { state.withLock { $0.isExpired = true } }
    func report(_ done: Double, of total: Double) { state.withLock { $0.progress.append(done / total) } }
    func say(_ title: String, _ subtitle: String) {
        state.withLock { $0.said.append(title) }
        onSay?(subtitle)
    }
    func finish() async { state.withLock { $0.isFinished = true } }
}
