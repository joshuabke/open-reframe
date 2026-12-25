// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Accelerate
import AVFoundation
import Foundation
@_spi(Measuring) import ReframeCore

extension PassMethod {
    /// How the app did it until December 2026: one step after the other, nothing halved, and the small picture for the
    /// search for Cuts made by the CPU.
    static var before: PassMethod {
        var method = PassMethod.oneByOne
        method.extra = shrinkOnCPU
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

/// One way to do the work, or a part of it. It runs several times.
private struct Way: Sendable {
    let name: String
    /// The frames it is given.
    let frames: Int
    /// Gets an empty folder. Gives back the seconds if not all of its time counts, the Cuts if it looks for them, and more
    /// for the report.
    let run: @Sendable (URL) async throws -> (seconds: Double?, cuts: [Int]?, details: String)
}

/// Before and now take turns, in the order before, now, now, before, and all other ways run once in the first half and once
/// in the second, in reverse. So a device that gets warm, or something else that runs on it, does not decide.
/// - Parameter pairs: rounded up to an even number.
/// - Parameter cuts: where they are, if that is known.
func measureSearch(_ url: URL, frames wanted: Int, pairs: Int, cuts known: [Int]? = nil, in folder: URL, _ context: StepContext) async throws {
    let source = try await Source(url: url)
    let facts = source.facts, frames = min(wanted, source.timeline.length)
    context.log("Video \(facts.codec) \(facts.width)x\(facts.height), \(facts.bitDepth) Bit, \(facts.chroma.rawValue), "
        + "\(number(source.timeline.rate.framesPerSecond, 2)) Bilder je Sekunde")

    func pass(_ name: String, _ method: PassMethod, _ frames: Int) -> Way {
        Way(name: name, frames: frames) { folder in
            var method = method
            let times = PassTimes()
            method.times = times
            let result = try await ProxyPass(source, range: 0..<frames, folder: folder).run(method)
            let each = { (step: PassTimes.Step) in number(times[step] / Double(frames) * 1000) }
            return (nil, result.cuts, " (ms je Bild: warten auf Decoder \(each(.decoding)), auf GPU \(each(.drawing)), kleines Bild "
                + "\(each(.shrinking)), Encoder \(each(.encoding)), Stückwechsel \(each(.changing)); GPU arbeitet \(each(.gpu)))")
        }
    }
    var everySample = PassMethod(), withoutFilms = PassMethod()
    everySample.isQuick = false
    withoutFilms.writesFilms = false
    let before = pass("Vorher", .before, frames), now = pass("Jetzt", PassMethod(), frames)
    let half = max(1, min(frames, 240) / 2)
    let decoders = [
        Way(name: "Nur Decoder", frames: 2 * half) { _ in
            try await decodeOnly(source, 0..<2 * half)
            return (nil, nil, "")
        },
        Way(name: "Zwei Decoder zugleich, je eine Hälfte", frames: 2 * half) { _ in
            async let first: Void = decodeOnly(source, 0..<half)
            try await decodeOnly(source, half..<2 * half)
            try await first
            return (nil, nil, "")
        },
        Way(name: "Decoder verkleinert selbst auf ein Drittel", frames: 2 * half) { _ in
            let reader = try await FrameReader(url, format: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, size: (facts.width / 6 * 2, facts.height / 6 * 2))
            defer { reader.cancel() }
            while reader.frames < 2 * half, try autoreleasepool(invoking: { try reader.next() != nil }) {}
            return (nil, nil, "")
        },
    ]
    let parts = [
        pass("Jetzt, ohne Halbieren", everySample, frames),
        pass("Jetzt, ohne die Vorschau zu schreiben", withoutFilms, frames),
        Way(name: "Nur die Vorschau schreiben", frames: frames) { folder in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return (try await ProxyPass.writeOnly(source, frames, to: folder.appending(path: "film.mov")), nil, "")
        },
    ]
    let turns = [before, now, now, before], blocks = max(1, (pairs + 1) / 2)
    var order = decoders
    for block in 0..<blocks {
        if block == blocks / 2 { order += parts + parts.reversed() }
        order += turns
    }
    order += decoders.reversed()

    var speeds: [String: [Double]] = [:], found: [[Int]] = []
    // The first run starts the decoder, the encoder and the shaders, and counts for nothing.
    for (index, way) in ([pass("Anlauf, zählt nicht", PassMethod(), min(frames, 60))] + order).enumerated() {
        context.progress("\(context.title): \(way.name), Lauf \(index + 1) von \(order.count + 1)")
        try? FileManager.default.removeItem(at: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await letMemorySettle()
        let load = loadWord(), heat = thermalWord()
        do {
            let ((result, whole), memory) = try await watchingMemory {
                let watch = Stopwatch()
                return (try await way.run(folder), watch.seconds)
            }
            let speed = Double(way.frames) / (result.seconds ?? whole)
            context.log("\(way.name): \(number(speed)) je Sekunde\(result.details), \(memory.text), Wärme \(heat)\(load)")
            guard index > 0 else { continue }
            speeds[way.name, default: []].append(speed)
            if let cuts = result.cuts { found.append(cuts) }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Some decoders cannot do what they are asked for here. The app itself has to work.
            if decoders.contains(where: { $0.name == way.name }) { context.log("\(way.name): \(describe(error))") } else { throw error }
        }
    }

    context.log("Mitte (kleinster bis größter Wert), Bilder je Sekunde:")
    for way in decoders + [before, now] + parts {
        guard let values = speeds[way.name] else { continue }
        context.log("  \(way.name): \(number(median(values))) (\(values.sorted().map { number($0) }.joined(separator: ", ")))")
    }
    context.log(verdict(before: speeds[before.name] ?? [], now: speeds[now.name] ?? [], decoder: speeds[decoders[0].name] ?? []))
    let expected = known ?? found[0]
    for cuts in found where cuts != expected { context.fail("Schnitte \(cuts) statt \(expected)") }
    if found.allSatisfy({ $0 == expected }) {
        context.log("\(expected.count) Schnitte, in jedem Lauf \(known == nil ? "dieselben" : "richtig")")
    }
}

private func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
}

/// How much faster it is, and whether the values say so at all.
func verdict(before: [Double], now: [Double], decoder: [Double]) -> String {
    guard let slowest = now.min(), let fastest = before.max(), !decoder.isEmpty else { return "Kein Vergleich" }
    var text = "Jetzt das \(number(median(now) / median(before), 2))-fache von vorher und \(number(median(now) / median(decoder) * 100, 0)) % von dem, was "
        + "der Decoder allein schafft"
    // The new way may reach the limit, so a little more is chance.
    if median(decoder) * 1.1 < max(median(now), median(before)) {
        text += ". UNGÜLTIG: Der Decoder allein war langsamer als der ganze Durchgang, also hat etwas anderes gestört"
    } else if slowest <= fastest, now.max()! >= before.min()! {
        text += ". UNSICHER: Die Werte von vorher und jetzt überschneiden sich"
    }
    return text
}

/// What else runs on the device: how many threads wanted a core in the last minute. Empty if the system does not say.
private func loadWord() -> String {
    var load = 0.0
    return getloadavg(&load, 1) == 1 ? ", Last \(number(load))" : ""
}
