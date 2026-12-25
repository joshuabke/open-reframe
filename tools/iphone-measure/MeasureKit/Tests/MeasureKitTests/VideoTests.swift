// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import Testing
@testable import MeasureKit

/// Real encodes and decodes, small and short.
@Suite(.serialized) struct VideoTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "measure-\(UUID().uuidString)")

    @Test(arguments: [
        ClipSpec(640, 360, .hevc, bits: 8, .c420, megabits: 4),
        ClipSpec(640, 360, .hevc, bits: 10, .c420, megabits: 4),
        ClipSpec(640, 360, .h264, bits: 8, .c420, megabits: 4),
        ClipSpec(640, 360, .proRes422HQ, bits: 10, .c422, megabits: 40),
    ])
    func everyPictureWrittenIsReadAgain(_ spec: ClipSpec) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "clip.mov")
        let (encoded, facts) = try await makeClip(spec, frames: 40, at: url)
        #expect(encoded.bytes > 0)
        #expect(facts.matches(spec))
        if spec.codec == .hevc {
            var other = spec
            other.bits = spec.bits == 8 ? 10 : 8
            #expect(!facts.matches(other))
        }
        let decoded = try await decodeClip(url, format: spec.pixelFormat)
        #expect(decoded.frames == 40)
        #expect(decoded.pixelFormat == spec.pixelFormat)
        #expect(decoded.width == 640 && decoded.height == 360)
        #expect(decoded.metal == "ja, Ebenen: 2")
        #expect(try await decodeClip(url, format: nil, limit: 5).frames == 5)
    }

    @Test func theReportNamesFormatsAndSpeedAndCleansUp() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let copied = folder.appending(path: "copied")
        let spec = ClipSpec(640, 360, .hevc, bits: 10, .c420, megabits: 4)
        try await makeClip(spec, frames: 20, at: copied.appending(path: "Geheimer Name.mov"))
        try Data("kein Video".utf8).write(to: copied.appending(path: "kaputt.mov"))
        var options = MeasureOptions(workDirectory: folder.appending(path: "work"), copiedVideos: copied)
        options.frames = 30
        options.includesLongRun = false
        let store = ReportStore(directory: folder)
        await runSteps(foregroundSteps(options, specs: [spec]), store: store, phase: AppPhase()) { _ in }
        let report = try #require(store.report)
        #expect(report.steps.map(\.state) == [.done, .done, .done, .done, .done, .failed, .failed, .done])
        // A peak belongs to one measurement, and the formats the app does not want cannot spoil it.
        let decoding = try #require(report.steps.first { $0.id == "decode-\(spec.id)" })
        #expect(decoding.lines.count { $0.contains(" Bilder, ") && $0.contains("Speicher ") } == 2)
        #expect(!decoding.lines.contains { $0.contains("y416") })
        let formats = try #require(report.steps.first { $0.id == "formats-\(spec.id)" })
        #expect(formats.lines.contains { $0.contains("y416") })
        #expect(report.text.contains("Datei hvc1 640x360, 10 Bit, 4:2:0"))
        #expect(report.text.contains("Verlangt x420: x420 640x360, 30 Bilder"))
        #expect(report.text.contains("Ausgeschaltet"))
        #expect(!report.text.contains("Geheimer"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "work").path).isEmpty)
    }

    @Test func aMissingTestVideoIsAFailureNotACrash() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let options = MeasureOptions(workDirectory: folder.appending(path: "work"))
        let spec = ClipSpec(64_000, 64_000, .hevc, bits: 8, .c420, megabits: 1)
        let store = ReportStore(directory: folder)
        var off = options
        off.includesLongRun = false
        await runSteps(foregroundSteps(off, specs: [spec]), store: store, phase: AppPhase()) { _ in }
        #expect(store.report?.steps.map(\.state) == [.failed, .failed, .failed, .done])
        #expect(store.report?.text.contains("Kein Testvideo, weil das Kodieren nicht ging") == true)
    }

    @Test func theSearchFindsTheSameCutsEveryWay() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var options = MeasureOptions(workDirectory: folder.appending(path: "work"))
        (options.searchFrames, options.searchPairs) = (320, 2)
        let store = ReportStore(directory: folder)
        let spec = ClipSpec(1280, 720, .hevc, bits: 10, .c420, megabits: 20)
        await runSteps(searchSteps(options, spec: spec), store: store, phase: AppPhase()) { _ in }
        let report = try #require(store.report)
        #expect(report.isSearch)
        #expect(report.steps.map(\.state) == [.done])
        let lines = report.steps[0].lines
        #expect(lines.contains("3 Schnitte, in jedem Lauf richtig"))
        #expect(lines.count { $0.hasPrefix("Vorher: ") } == 2)
        #expect(lines.count { $0.hasPrefix("Jetzt: ") } == 2)
        for name in ["Nur Decoder", "Zwei Decoder zugleich", "Decoder verkleinert", "Jetzt, ohne Halbieren", "Jetzt, ohne die Vorschau", "Nur die Vorschau"] {
            #expect(lines.count { $0.hasPrefix(name) } == 2)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "work").path).isEmpty)
    }

    @Test func theVerdictSaysWhenTheValuesProveNothing() {
        #expect(verdict(before: [30, 31, 29, 30], now: [60, 58, 62, 60], decoder: [60, 60])
            == "Jetzt das 2,00-fache von vorher und 100 % von dem, was der Decoder allein schafft")
        #expect(verdict(before: [120, 109], now: [108, 96], decoder: [160]).contains("UNSICHER") == false)
        #expect(verdict(before: [120, 100], now: [130, 110], decoder: [160]).contains("UNSICHER"))
        #expect(verdict(before: [120, 109], now: [108, 96], decoder: [83]).contains("UNGÜLTIG"))
    }

    @Test func theLongRunReadsTheClipAgainAndAgain() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = folder.appending(path: "clip.mov")
        try await makeClip(ClipSpec(1280, 720, .hevc, bits: 10, .c420, megabits: 8), frames: 50, at: clip)
        let (samples, tooHot) = try await proxyRun(
            clip: clip, frames: 420, sampleEvery: 100, workDirectory: folder, heat: { .serious }) { _ in }
        #expect(!tooHot)
        #expect(samples.map(\.frame) == [100, 200, 300, 400, 420])
        #expect(samples.allSatisfy { $0.perSecond > 0 && $0.memory > 0 })
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["clip.mov"])
    }

    @Test func theLongRunEndsWhenTheIPhoneGetsTooHotAndSaysWhere() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = folder.appending(path: "clip.mov")
        try await makeClip(ClipSpec(1280, 720, .hevc, bits: 10, .c420, megabits: 8), frames: 50, at: clip)
        let start = ContinuousClock.now
        let (samples, tooHot) = try await proxyRun(
            clip: clip, frames: 60_000, sampleEvery: 100, workDirectory: folder,
            heat: { ContinuousClock.now - start > .seconds(2) ? .critical : .fair }) { _ in }
        #expect(tooHot)
        #expect(samples.map(\.frame) == samples.map(\.frame).sorted())
        let last = try #require(samples.last)
        #expect(last.frame > 0 && last.frame < 60_000)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["clip.mov"])
    }

    @Test func theBackgroundLoadCountsWhereEachPictureWasFinished() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let phase = AppPhase()
        let load = try await BackgroundLoad(workDirectory: folder, phase: phase, frames: 30)
        let leaving = Task { try await Task.sleep(for: .seconds(2)); phase.left() }
        let ending = await load.run(seconds: 3, expired: { false }) { _ in }
        try await leaving.value
        #expect(ending == .completed)
        let text = load.lines().joined(separator: "\n")
        for part in ["Dekodieren", "Kodieren", "Metal"] {
            #expect(text.contains("\(part): lief im Hintergrund bis zum Schluss, bis Bild "))
        }
        #expect(!text.contains("Fehler"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func theBackgroundLoadEndsWhenNobodyLeavesOrTheSystemEndsIt() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let phase = AppPhase()
        let load = try await BackgroundLoad(workDirectory: folder, phase: phase, frames: 5)
        #expect(await load.run(seconds: 9, waitToLeave: 1, expired: { false }) { _ in } == .neverLeft)
        #expect(await load.run(seconds: 9, expired: { true }) { _ in } == .expired)
    }

    @Test func aPartThatStopsInTheBackgroundIsNamedWithItsLastPicture() {
        var tally = BackgroundLoad.Tally()
        for _ in 0..<10 { tally.count(inBackground: false, second: 0) }
        #expect(tally.verdict(backgroundSeconds: 60) == "im Hintergrund kein Bild, das letzte war Bild 10")
        tally.count(inBackground: true, second: 4)
        #expect(tally.verdict(backgroundSeconds: 60)
            == "lief im Hintergrund bis Bild 11, dann nach 4 s nicht mehr")
        #expect(tally.verdict(backgroundSeconds: 6) == "lief im Hintergrund bis zum Schluss, bis Bild 11")
        #expect(tally.verdict(backgroundSeconds: 0) == "im Hintergrund nicht gemessen")
    }
}
