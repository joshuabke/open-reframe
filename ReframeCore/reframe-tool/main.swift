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
    default:
        fail("""
        usage: reframe-tool info <video>             what the file says about itself, and its Timeline
               reframe-tool cuts <video>             the Cuts, as JSON
               reframe-tool proxy <video> <folder>   the same, and keeps the Proxy. Goes on after an interruption.
        """, code: 64)
    }
} catch {
    fail("cannot read the video: \(error)", code: 1)
}
