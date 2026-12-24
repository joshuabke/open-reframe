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

func suggest(_ source: Source, _ ratio: TargetRatio, proxy folder: URL) async throws {
    let found = try await ProxyPass(source, folder: folder).run()
    let shots = ShotList(range: 0 ..< source.timeline.length, cuts: found.cuts)
    let formula = CropFormula(sourceRatio: source.facts.aspectRatio, targetRatio: ratio.value, rate: source.timeline.rate)
    let autoframe = Autoframe(proxy: folder, range: shots.range, formula: formula, sourceRatio: source.facts.aspectRatio)
    let start = ContinuousClock.now
    let suggestions = try await withQuietOutput {
        try await autoframe.run(shots.forAutoframe) { done in
            FileHandle.standardError.write(Data("\r\(done) of \(shots.count) Shots".utf8))
        }
    }
    let time = ContinuousClock.now - start
    FileHandle.standardError.write(Data("\n".utf8))
    let looks = try await withQuietOutput { try await autoframe.looks(of: shots.map(\.frames)) }
    let result = shots.withSuggestions(suggestions)
    try printJSON(Suggested(ratio: ratio, rate: source.timeline.rate, seconds: time / .seconds(1), shots: suggestions.enumerated().map { index, found in
        Suggested.Shot(
            start: found.shot.lowerBound, end: found.shot.upperBound, crop: found.crop, confidence: found.confidence,
            isUnsure: result[index].isUnsure, doubts: found.doubts, movement: found.movement,
            similar: result.similar(to: index, looks).map { .init(start: $0.shot.lowerBound, distance: $0.distance) }
        )
    }))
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
    case ("suggest", 3), ("suggest", 4):
        let sides = (arguments.count == 4 ? arguments[3] : "9:16").split(separator: ":").map { Int($0) ?? 0 }
        guard sides.count == 2, let ratio = TargetRatio(sides[0], sides[1]) else { fail("the ratio is two numbers, as in 9:16", code: 64) }
        try await suggest(Source(url: URL(fileURLWithPath: arguments[1])), ratio, proxy: proxyFolder(arguments[2]))
    default:
        fail("""
        usage: reframe-tool info <video>             what the file says about itself, and its Timeline
               reframe-tool cuts <video>             the Cuts, as JSON
               reframe-tool proxy <video> <folder>   the same, and keeps the Proxy. Goes on after an interruption.
               reframe-tool suggest <video> <folder> [9:16]
                                                     what Autoframe finds for every Shot, as JSON. Needs the Proxy or makes it.
        """, code: 64)
    }
} catch {
    fail("cannot read the video: \(error)", code: 1)
}
