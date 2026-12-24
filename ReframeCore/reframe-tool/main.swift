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

<<<<<<< HEAD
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

=======
>>>>>>> origin/main
func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

<<<<<<< HEAD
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

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("info", 2):
        let source = try await Source(url: URL(fileURLWithPath: arguments[1]))
        let timeline = source.timeline
        try printJSON(Info(source: source.facts, timeline: .init(
            rate: timeline.rate, isConstant: timeline.isConstant, frames: timeline.length, zero: MediaTime(timeline.zero)
        )))
    case ("export", 4):
        let order = try JSONDecoder().decode(Order.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[2])))
        try await export(Source(url: URL(fileURLWithPath: arguments[1])), order, to: URL(fileURLWithPath: arguments[3]))
    default:
        fail("""
        usage: reframe-tool info <video>                          what the file says about itself, and its Timeline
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
=======
let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, arguments.first == "info", let path = arguments.last else {
    fail("usage: reframe-tool info <video>", code: 64)
}
do {
    let source = try await Source(url: URL(fileURLWithPath: path))
    let timeline = source.timeline
    let info = Info(source: source.facts, timeline: .init(
        rate: timeline.rate, isConstant: timeline.isConstant, frames: timeline.length, zero: MediaTime(timeline.zero)
    ))
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(info), as: UTF8.self))
} catch {
    fail("cannot read the video: \(error)", code: 1)
>>>>>>> origin/main
}
