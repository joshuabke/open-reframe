// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
@_spi(Measuring) import ReframeCore

/// The pass of the app itself over a video, as it is now and as it was before frames overlapped, and the decoder alone:
/// nothing can be faster than that.
struct SearchRun: Sendable {
    var frames: Int
    var seconds: Double
    var memory: MemoryUse
    /// Nil for the decoder alone.
    var pass: (times: PassTimes, result: ProxyPass.Result)?

    var perSecond: Double { Double(frames) / seconds }

    var line: String {
        let each = { (seconds: Double) in number(seconds / Double(frames) * 1000) }
        let speed = "\(number(perSecond)) je Sekunde, \(each(seconds)) ms je Bild"
        guard let times = pass?.times else { return "\(speed), \(memory.text)" }
        return "\(speed) (warten auf Decoder \(each(times[.decoding])), auf GPU \(each(times[.drawing])), "
            + "kleines Bild \(each(times[.shrinking])), Encoder \(each(times[.encoding])), "
            + "Stückwechsel \(each(times[.changing])); GPU arbeitet \(each(times[.gpu]))), \(memory.text)"
    }
}

/// - Parameter framesInFlight: nil runs the decoder alone.
func searchRun(_ source: Source, frames: Int, framesInFlight: Int?, in folder: URL) async throws -> SearchRun {
    try? FileManager.default.removeItem(at: folder)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await letMemorySettle()
    let range = 0..<min(frames, source.timeline.length)
    let ((seconds, pass), memory) = try await watchingMemory { () -> (Double, (PassTimes, ProxyPass.Result)?) in
        let watch = Stopwatch()
        guard let framesInFlight else {
            for try await _ in source.frames(range) {}
            return (watch.seconds, nil)
        }
        let times = PassTimes()
        let result = try await ProxyPass(source, range: range, folder: folder).run(framesInFlight: framesInFlight, times: times)
        return (watch.seconds, (times, result))
    }
    return SearchRun(frames: range.count, seconds: seconds, memory: memory, pass: pass)
}

/// Before and now take turns, so that a device that gets warm does not decide.
func measureSearch(_ url: URL, frames: Int, in folder: URL, _ context: StepContext) async throws {
    let source = try await Source(url: url)
    let facts = source.facts
    context.log("Video \(facts.codec) \(facts.width)x\(facts.height), \(facts.bitDepth) Bit, \(facts.chroma.rawValue), "
        + "\(number(source.timeline.rate.framesPerSecond, 2)) Bilder je Sekunde")
    let now = ProxyPass.framesInFlight
    var runs: [(isNow: Bool, run: SearchRun)] = []
    for (name, framesInFlight) in [("Nur Decoder", nil), ("Vorher", 1), ("Jetzt", now), ("Vorher", 1), ("Jetzt", now)] as [(String, Int?)] {
        context.progress("\(context.title): \(name)")
        let run = try await searchRun(source, frames: frames, framesInFlight: framesInFlight, in: folder)
        context.log("\(name): \(run.line), Wärme \(thermalWord())")
        if framesInFlight != nil { runs.append((framesInFlight == now, run)) }
    }
    let speed = { (isNow: Bool) in
        let own = runs.filter { $0.isNow == isNow }.map(\.run)
        return Double(own.reduce(0) { $0 + $1.frames }) / own.reduce(0) { $0 + $1.seconds }
    }
    context.log("Zusammen: \(number(speed(false))) je Sekunde vorher, \(number(speed(true))) jetzt, "
        + "das \(number(speed(true) / speed(false), 2))-fache")
    let cuts = runs.compactMap { $0.run.pass?.result.cuts }
    if Set(cuts).count == 1 { context.log("Schnitte in allen Läufen gleich: \(cuts[0].count)") } else { context.fail("Die Schnitte sind verschieden") }
}
