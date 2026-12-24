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
        // The pass deletes pieces it cannot use. Nobody's own files may be among them.
        let content = (try? files.contentsOfDirectory(atPath: arguments[2])) ?? []
        guard content.contains("0000.json") || content.allSatisfy({ $0.hasPrefix("0000.draft") }) else { fail("the folder holds something else", code: 73) }
        try await pass(Source(url: URL(fileURLWithPath: arguments[1])), into: URL(fileURLWithPath: arguments[2]))
    case ("export", 4):
        let order = try JSONDecoder().decode(Order.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[2])))
        try await export(Source(url: URL(fileURLWithPath: arguments[1])), order, to: URL(fileURLWithPath: arguments[3]))
    default:
        fail("""
        usage: reframe-tool info <video>                          what the file says about itself, and its Timeline
               reframe-tool cuts <video>                          the Cuts, as JSON
               reframe-tool proxy <video> <folder>                the same, and keeps the Proxy. Goes on after an interruption.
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
