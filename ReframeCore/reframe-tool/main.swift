// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import ReframeCore

struct Info: Encodable {
    struct Time: Encodable {
        var rate: FrameRate
        var isConstant: Bool
        var frames: Int
        var zero: MediaTime
    }

    var source: SourceFacts
    var timeline: Time
}

/// What `export` reads: the Crops of a film, written by hand or by a script. This is not the file of a Project.
struct Order: Decodable {
    struct Shot: Decodable {
        /// First frame, and the one after the last.
        var start: Int
        var end: Int
        var framing: Framing?
    }

    /// Width to height, [9, 16].
    var ratio: [Double]
    var size: Export.Size?
    var codec: Export.Codec?
    /// Highest speed in widths of the Crop per second.
    var highestSpeed: Double?
    var shots: [Shot]
}

struct Exported: Encodable {
    var width: Int
    var height: Int
    var codec: Export.Codec
    var frames: Int
    var sound: Export.SoundHandling
}

struct Found: Encodable {
    var rate: FrameRate
    var frames: Int
    /// First frame of every new Shot.
    var cuts: [Int]
    var replacedFrames: Int
}

struct Suggested: Encodable {
    struct Shot: Encodable {
        struct Similar: Encodable {
            var start: Int
            var distance: Double
        }

        var start: Int
        var end: Int
        var crop: KeyCrop
        var confidence: Double
        var isUnsure: Bool
        var doubts: [Doubt]
        /// Both ends, if a Movement is possible.
        var movement: CropPath?
        var similar: [Similar]
    }

    var ratio: TargetRatio
    var rate: FrameRate
    var seconds: Double
    var shots: [Shot]
    /// First frame of every Shot in which there was nothing to keep inside. They keep their Crop.
    var withoutSubject: [Int]
}

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func printJSON(_ value: some Encodable) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(value), as: UTF8.self))
}

func export(_ source: Source, _ order: Order, to url: URL) async throws {
    guard order.ratio.count == 2, order.ratio.allSatisfy({ $0 > 0 }) else { fail("ratio needs two numbers, as in [9, 16]", code: 65) }
    let centred = Framing(path: CropPath(still: KeyCrop(cx: 0.5, cy: 0.5, s: 1)))
    let export = try Export(
        source, shots: order.shots.map { .init(frames: $0.start ..< max($0.start, $0.end), framing: $0.framing ?? centred) },
        targetRatio: order.ratio[0] / order.ratio[1], vmax: order.highestSpeed ?? 0.5, size: order.size ?? .social, codec: order.codec ?? .h264
    )
    let count = export.range.count
    let result = try await export.run(to: url) { done in
        if done.isMultiple(of: 100) || done == count { FileHandle.standardError.write(Data("\r\(done) of \(count)".utf8)) }
    }
    FileHandle.standardError.write(Data("\n".utf8))
    try printJSON(Exported(width: export.width, height: export.height, codec: export.codec, frames: result.frames, sound: result.sound))
}

func pass(_ source: Source, into folder: URL) async throws {
    let result = try await ProxyPass(source, folder: folder).run()
    let timeline = source.timeline
    try printJSON(Found(rate: timeline.rate, frames: timeline.length, cuts: result.cuts, replacedFrames: result.replacedFrames))
}

/// Vision writes remarks to the output now and then. They go where they do no harm.
func withQuietOutput<Result>(_ body: () async throws -> Result) async rethrows -> Result {
    let output = dup(STDOUT_FILENO)
    dup2(STDERR_FILENO, STDOUT_FILENO)
    defer {
        fflush(stdout)
        dup2(output, STDOUT_FILENO)
        close(output)
    }
    return try await body()
}

func suggest(_ source: Source, _ ratio: TargetRatio, _ attention: Attention, proxy folder: URL) async throws {
    let found = try await ProxyPass(source, folder: folder).run()
    let shots = ShotList(range: 0 ..< source.timeline.length, cuts: found.cuts)
    let formula = CropFormula(sourceRatio: source.facts.aspectRatio, targetRatio: ratio.value, rate: source.timeline.rate)
    let autoframe = Autoframe(proxy: folder, range: shots.range, formula: formula, sourceRatio: source.facts.aspectRatio, attention: attention)
    let start = ContinuousClock.now
    let result = try await withQuietOutput {
        try await autoframe.run(shots.forAutoframe) { done in
            FileHandle.standardError.write(Data("\r\(done) of \(shots.count) Shots".utf8))
        }
    }
    let time = ContinuousClock.now - start
    FileHandle.standardError.write(Data("\n".utf8))
    let looks = LookDistances(try await withQuietOutput { try await autoframe.looks(of: shots.map(\.frames)) })
    let framed = shots.withSuggestions(result, since: shots)
    let suggested = result.suggestions.map { suggestion in
        let index = framed.index(at: suggestion.shot.lowerBound)!
        return Suggested.Shot(
            start: suggestion.shot.lowerBound, end: suggestion.shot.upperBound, crop: suggestion.crop, confidence: suggestion.confidence,
            isUnsure: framed[index].isUnsure, doubts: suggestion.doubts, movement: suggestion.movement,
            similar: framed.similar(to: index, looks).map { .init(start: $0.shot.lowerBound, distance: $0.distance) }
        )
    }
    try printJSON(Suggested(
        ratio: ratio, rate: source.timeline.rate, seconds: time / .seconds(1), shots: suggested,
        withoutSubject: result.withoutSubject.map(\.lowerBound)
    ))
}

/// The pass deletes pieces it cannot use. Nobody's own files may be among them.
func proxyFolder(_ path: String) -> URL {
    let content = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    guard content.contains("0000.json") || content.allSatisfy({ $0.hasPrefix("0000.draft") }) else { fail("the folder holds something else", code: 73) }
    return URL(fileURLWithPath: path)
}

let arguments = Array(CommandLine.arguments.dropFirst())
let files = FileManager.default
do {
    switch (arguments.first, arguments.count) {
    case ("info", 2):
        let source = try await Source(url: URL(fileURLWithPath: arguments[1]))
        let timeline = source.timeline
        try printJSON(Info(source: source.facts, timeline: .init(
            rate: timeline.rate, isConstant: timeline.isConstant, frames: timeline.length, zero: MediaTime(timeline.zero)
        )))
    case ("cuts", 2):
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: folder) }
        try await pass(Source(url: URL(fileURLWithPath: arguments[1])), into: folder)
    case ("proxy", 3):
        try await pass(Source(url: URL(fileURLWithPath: arguments[1])), into: proxyFolder(arguments[2]))
    case ("suggest", 3), ("suggest", 4), ("suggest", 5):
        let attention = Attention(rawValue: arguments.count == 5 ? arguments[4] : "movement")
        guard [.movement, .people].contains(attention) else { fail("Autoframe looks at movement or at people", code: 64) }
        let sides = (arguments.count > 3 ? arguments[3] : "9:16").split(separator: ":").map { Int($0) ?? 0 }
        guard sides.count == 2, let ratio = TargetRatio(sides[0], sides[1]) else { fail("the ratio is two numbers, as in 9:16", code: 64) }
        try await suggest(Source(url: URL(fileURLWithPath: arguments[1])), ratio, attention, proxy: proxyFolder(arguments[2]))
    case ("export", 4):
        let order = try JSONDecoder().decode(Order.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[2])))
        try await export(Source(url: URL(fileURLWithPath: arguments[1])), order, to: URL(fileURLWithPath: arguments[3]))
    default:
        fail("""
        usage: reframe-tool info <video>                          what the file says about itself, and its Timeline
               reframe-tool cuts <video>                          the Cuts, as JSON
               reframe-tool proxy <video> <folder>                the same, and keeps the Proxy. Goes on after an interruption.
               reframe-tool suggest <video> <folder> [9:16 [people]]
                                                          what Autoframe finds for every Shot, as JSON: what moves, or people first.
                                                          Needs the Proxy or makes it.
               reframe-tool export <video> <shots.json> <mp4>     the finished film. shots.json:
                 {"ratio": [9, 16], "size": "social", "codec": "h264", "highestSpeed": 0.5, "shots": [
                   {"start": 0, "end": 120},
                   {"start": 120, "end": 300, "framing": {"zoom": 1, "path":
                     {"start": {"cx": 0.3, "cy": 0.5, "s": 1}, "end": {"cx": 0.6, "cy": 0.5, "s": 0.8}}}}]}
                 size: social or maximum, codec: h264 or hevc. Only ratio and shots are needed.
        """, code: 64)
    }
} catch {
    fail("failed: \(error)", code: 1)
}
