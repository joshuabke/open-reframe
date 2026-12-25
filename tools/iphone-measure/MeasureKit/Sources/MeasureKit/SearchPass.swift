// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import AVFoundation
import Foundation
@_spi(Measuring) import ReframeCore

/// Runs `body` with a folder that is empty before and gone afterwards, and watches time and memory.
private func searchRun<T: Sendable>(in folder: URL, _ body: () async throws -> T) async throws -> (T, seconds: Double, memory: MemoryUse) {
    try? FileManager.default.removeItem(at: folder)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await letMemorySettle()
    let ((result, seconds), memory) = try await watchingMemory {
        let watch = Stopwatch()
        return (try await body(), watch.seconds)
    }
    return (result, seconds, memory)
}

extension PassMethod {
    /// How the app did it until December 2026: one step after the other, nothing halved, and the small picture for the
    /// search for Cuts made by the CPU.
    static var before: PassMethod {
        var method = PassMethod.oneByOne
        method.extra = shrinkOnCPU
        return method
    }

    static var everySample: PassMethod {
        var method = PassMethod()
        method.isQuick = false
        return method
    }
}

private func shrinkOnCPU(_ buffer: CVPixelBuffer) throws {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    for plane in 0..<2 {
        var source = vImage_Buffer(
            data: CVPixelBufferGetBaseAddressOfPlane(buffer, plane), height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(buffer, plane)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(buffer, plane)), rowBytes: CVPixelBufferGetBytesPerRowOfPlane(buffer, plane))
        var cells = [UInt8](repeating: 0, count: 64 * 36 * (plane + 1))
        let error = cells.withUnsafeMutableBytes { cells in
            var target = vImage_Buffer(data: cells.baseAddress, height: 36, width: 64, rowBytes: 64 * (plane + 1))
            return (plane == 0 ? vImageScale_Planar8 : vImageScale_CbCr8)(&source, &target, nil, vImage_Flags(kvImageDoNotTile))
        }
        guard error == kvImageNoError else { throw MeasureError("Verkleinern auf der CPU", status: OSStatus(error)) }
    }
}

/// Reads `range` with the decoder alone.
private func decodeOnly(_ source: Source, _ range: Range<Int>) async throws {
    for try await _ in source.frames(range) {}
}

/// Before and now take turns, so that a device that gets warm does not decide.
/// - Parameter cuts: where they are, if that is known.
func measureSearch(_ url: URL, frames wanted: Int, pairs: Int, cuts known: [Int]? = nil, in folder: URL, _ context: StepContext) async throws {
    let source = try await Source(url: url)
    let facts = source.facts, frames = min(wanted, source.timeline.length)
    context.log("Video \(facts.codec) \(facts.width)x\(facts.height), \(facts.bitDepth) Bit, \(facts.chroma.rawValue), "
        + "\(number(source.timeline.rate.framesPerSecond, 2)) Bilder je Sekunde")

    // How fast the pictures can come at all, and whether another way to ask for them is faster.
    let half = min(frames, 300) / 2
    let decoders: [(String, @Sendable () async throws -> Void)] = [
        ("Nur Decoder", { try await decodeOnly(source, 0..<2 * half) }),
        ("Zwei Decoder zugleich, je eine Hälfte", {
            async let first: Void = decodeOnly(source, 0..<half)
            try await decodeOnly(source, half..<2 * half)
            try await first
        }),
        ("Decoder verkleinert selbst auf ein Drittel", {
            let reader = try await FrameReader(url, format: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, size: (facts.width / 6 * 2, facts.height / 6 * 2))
            defer { reader.cancel() }
            while reader.frames < 2 * half, try autoreleasepool(invoking: { try reader.next() != nil }) {}
        }),
    ]
    for (name, decode) in decoders {
        context.progress("\(context.title): \(name)")
        await context.note(name) {
            let (_, seconds, memory) = try await searchRun(in: folder, decode)
            return "\(number(Double(2 * half) / seconds)) je Sekunde, \(memory.text)"
        }
    }

    var speeds: [String: [Double]] = [:], found: [[Int]] = []
    let turns = Array(repeating: [("Vorher", PassMethod.before), ("Jetzt", PassMethod())], count: pairs).joined() + [("Jetzt, ohne Halbieren", .everySample)]
    for (index, (name, method)) in turns.enumerated() {
        context.progress("\(context.title): \(name), Lauf \(index + 1) von \(turns.count)")
        let times = PassTimes()
        var method = method
        method.times = times
        let pass = try ProxyPass(source, range: 0..<frames, folder: folder), chosen = method
        let (result, seconds, memory) = try await searchRun(in: folder) { try await pass.run(chosen) }
        let each = { (seconds: Double) in number(seconds / Double(frames) * 1000) }
        context.log("\(name): \(number(Double(frames) / seconds)) je Sekunde, \(each(seconds)) ms je Bild "
            + "(warten auf Decoder \(each(times[.decoding])), auf GPU \(each(times[.drawing])), kleines Bild \(each(times[.shrinking])), "
            + "Encoder \(each(times[.encoding])), Stückwechsel \(each(times[.changing])); GPU arbeitet \(each(times[.gpu]))), "
            + "\(memory.text), Wärme \(thermalWord())")
        speeds[name, default: []].append(Double(frames) / seconds)
        found.append(result.cuts)
    }
    let median = { (name: String) in
        let sorted = speeds[name, default: [0]].sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
    context.log("Mitte aus je \(pairs): \(number(median("Vorher"))) je Sekunde vorher, \(number(median("Jetzt"))) jetzt, "
        + "das \(number(median("Jetzt") / median("Vorher"), 2))-fache")
    let expected = known ?? found[0]
    for cuts in found where cuts != expected { context.fail("Schnitte \(cuts) statt \(expected)") }
    if found.allSatisfy({ $0 == expected }) {
        context.log("\(expected.count) Schnitte, in jedem Lauf \(known == nil ? "dieselben" : "richtig")")
    }
}
