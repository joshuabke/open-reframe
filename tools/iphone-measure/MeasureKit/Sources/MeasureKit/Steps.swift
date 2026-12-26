// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import VideoToolbox

public struct MeasureOptions: Sendable {
    /// Pictures per test video.
    public var frames = 300
    /// The long run reads a video of this length again and again until it has read `longFrames`.
    var longClipFrames: Int { min(1500, longFrames) }
    /// 40 minutes at 25 pictures per second.
    public var longFrames = 60_000
    public var includesLongRun = true
    /// Pictures the pass of the app goes over: a whole piece of the Proxy and the start of the next one.
    public var searchFrames = 340
    /// So often the pass runs the old way and the new way.
    public var searchPairs = 4
    /// What the test without the GPU decodes: 4K, and as large as open gate recordings get.
    public var awaySources = [ClipSpec.long, .search]
    /// Pictures of its test videos.
    public var awayFrames = 150
    /// Pictures each scaler draws in the foreground.
    public var awayRepeats = 20
    /// Seconds for each way at most, at least half of it.
    public var awaySeconds = 10.0
    /// Seconds the whole run may take, from its start.
    public var awayBudget = 460.0
    /// Seconds to wait for the user to leave the app.
    public var awayPatience = 600.0
    /// Milliseconds between two looks at the state.
    public var awayTick = 500
    /// Where the test videos are written.
    public var workDirectory: URL
    /// Videos from elsewhere, decoded as well.
    public var copiedVideos: URL?

    public init(workDirectory: URL, copiedVideos: URL? = nil) {
        self.workDirectory = workDirectory
        self.copiedVideos = copiedVideos
    }
}

/// All measurements in the foreground. The long run comes last.
public func foregroundSteps(_ options: MeasureOptions, specs: [ClipSpec] = ClipSpec.all) -> [MeasureStep] {
    var steps = specs.flatMap { spec -> [MeasureStep] in
        let url = options.workDirectory.appending(path: "\(spec.id).mov")
        return [
            MeasureStep(id: "encode-\(spec.id)", title: "Kodieren \(spec.title)") {
                try await measureEncoding(spec, frames: options.frames, to: url, $0)
            },
            MeasureStep(id: "decode-\(spec.id)", title: "Dekodieren \(spec.title)") {
                try requireVideo(url)
                try await measureDecoding(url, expected: options.frames, $0)
            },
            MeasureStep(id: "formats-\(spec.id)", title: "Weitere Pixelformate \(spec.title)") {
                defer { try? FileManager.default.removeItem(at: url) }
                try requireVideo(url)
                try await tryFormats(url, $0)
            },
        ]
    }
    for (index, url) in copiedVideos(in: options.copiedVideos).enumerated() {
        // Any other name is the user's and stays out of the report.
        let known = ClipSpec.all.first { url.deletingPathExtension().lastPathComponent == $0.id }
        let title = known.map { "vom Mac kopiert, \($0.title)" } ?? "eigenes Video \(index + 1)"
        steps.append(MeasureStep(id: "copied-\(index + 1)", title: "Dekodieren: \(title)") {
            try await measureDecoding(url, limit: max(options.frames, 300), $0)
        })
        steps.append(MeasureStep(id: "copied-\(index + 1)-formats", title: "Weitere Pixelformate: \(title)") {
            try await tryFormats(url, $0)
        })
    }
    steps.append(MeasureStep(id: "long", title: "Langer Lauf: 4K lesen und Vorschau schreiben") {
        guard options.includesLongRun else { return $0.log("Ausgeschaltet") }
        try await measureLongRun(options, $0)
    })
    return steps
}

let searchPrefix = "search-"

/// Only the pass of the app itself, about three minutes.
public func searchSteps(_ options: MeasureOptions, spec: ClipSpec = .search) -> [MeasureStep] {
    let folder = options.workDirectory.appending(path: "search")
    return [MeasureStep(id: "\(searchPrefix)\(spec.id)", title: "Suche nach Schnitten in \(spec.title)") { context in
        let url = options.workDirectory.appending(path: "search-\(spec.id).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        // One of them is on the last frame of a piece.
        let cuts = [97, 160, 299, 320].filter { $0 < options.searchFrames }
        try await makeClip(spec, frames: options.searchFrames, cuts: cuts, at: url) {
            context.progress("Testvideo, Bild \($0) von \(options.searchFrames)")
        }
        try await measureSearch(url, frames: options.searchFrames, pairs: options.searchPairs, cuts: cuts, in: folder, context)
    }] + ownVideos(in: options.copiedVideos).map { index, url in
        MeasureStep(id: "\(searchPrefix)copied-\(index + 1)", title: "Suche nach Schnitten: eigenes Video \(index + 1)") {
            try await measureSearch(url, frames: options.searchFrames, pairs: options.searchPairs, in: folder, $0)
        }
    }
}

private func requireVideo(_ url: URL) throws {
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw MeasureError("Kein Testvideo, weil das Kodieren nicht ging")
    }
}

func copiedVideos(in directory: URL?) -> [URL] {
    guard let directory else { return [] }
    let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
    return files.filter { ["mov", "mp4", "m4v"].contains($0.pathExtension.lowercased()) }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
}

/// The copied videos that are not from the Mac, with their number among all of them.
private func ownVideos(in directory: URL?) -> [(Int, URL)] {
    copiedVideos(in: directory).enumerated().filter { _, url in
        !ClipSpec.all.contains { url.deletingPathExtension().lastPathComponent == $0.id }
    }.map { ($0.offset, $0.element) }
}

/// Writes the test videos an iPhone may not be able to make itself.
public func makeVideosForIPhone(
    in directory: URL, frames: Int = 300, status: @escaping @Sendable (String) -> Void
) async throws {
    for spec in ClipSpec.madeElsewhere {
        let url = directory.appending(path: "\(spec.id).mov")
        if fileSize(url) > 0 { continue }
        try await makeClip(spec, frames: frames, at: url)
        status("\(url.lastPathComponent): \(try await clipFacts(url).text)")
    }
}

/// Encodes a test video and makes sure that it is what was asked for. It gets its name only when it is complete, so
/// that a later step or copy never takes one the app was ended in.
@discardableResult
func makeClip(
    _ spec: ClipSpec, frames: Int, cuts: [Int] = [], at url: URL, progress: @Sendable (Int) -> Void = { _ in }
) async throws -> (EncodeResult, ClipFacts) {
    let directory = url.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let expected = Int64(spec.megabits) * 1_000_000 / 8 * Int64(frames) / Int64(ClipSpec.rate)
    if let free = freeSpace(at: directory), free < expected * 3 / 2 + 1_000_000_000 {
        throw MeasureError("Zu wenig Speicherplatz: \(free / 1_000_000) MB frei, das Video braucht \(expected / 1_000_000) MB")
    }
    let partial = url.appendingPathExtension("partial.mov")
    defer { try? FileManager.default.removeItem(at: partial) }
    let result = try await encodeClip(spec, frames: frames, cuts: cuts, to: partial, progress: progress)
    let facts = try await clipFacts(partial)
    guard facts.matches(spec) else { throw MeasureError("Die Datei ist \(facts.text) statt \(spec.title)") }
    try? FileManager.default.removeItem(at: url)
    try FileManager.default.moveItem(at: partial, to: url)
    return (result, facts)
}

private func measureEncoding(_ spec: ClipSpec, frames: Int, to url: URL, _ context: StepContext) async throws {
    await context.note("Encoder") { try encoderIsHardware(spec) ? "Hardware" : "Software" }
    let (result, facts) = try await makeClip(spec, frames: frames, at: url) {
        context.progress("\(context.title), Bild \($0) von \(frames)")
    }
    context.log("\(result.frames) Bilder, \(number(result.perSecond)) je Sekunde, "
        + "davon \(number(result.drawing / Double(result.frames) * 1000)) ms je Bild für das Zeichnen des Testbilds")
    context.log("Eingabe \(fourCC(spec.pixelFormat)), Datei \(facts.text), \(number(result.megabits, 0)) Mbit/s")
}

/// Pixel formats the app could work with. Asked for one by one.
private let candidates: [OSType] = [
    kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange,
    kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,
    kCVPixelFormatType_422YpCbCr16BiPlanarVideoRange, kCVPixelFormatType_422YpCbCr10, kCVPixelFormatType_422YpCbCr16,
    kCVPixelFormatType_4444AYpCbCr16, kCVPixelFormatType_32BGRA,
]

/// `expected` is the number of pictures the video must have; without it the reading stops at `limit`.
private func measureDecoding(
    _ url: URL, expected: Int? = nil, limit: Int = .max, _ context: StepContext
) async throws {
    let facts = try await clipFacts(url)
    context.log("Datei \(facts.text)")
    await context.note("Decoder") {
        let decoder = try await decoderFacts(url)
        let kind = decoder.hardware.map { $0 ? "Hardware" : "Software" } ?? "Hardware oder Software nicht erkennbar"
        return "\(kind), gibt von sich aus \(fourCC(decoder.pixelFormat)) heraus"
    }

    func measure(_ format: OSType?) async throws -> String {
        try await letMemorySettle()
        let (result, memory) = try await watchingMemory {
            try await decodeClip(url, format: format, limit: limit) {
                context.progress("\(context.title), Bild \($0)")
            }
        }
        if let expected, result.frames != expected {
            throw MeasureError("Nur \(result.frames) von \(expected) Bildern gelesen")
        }
        return "\(fourCC(result.pixelFormat)) \(result.width)x\(result.height), \(result.frames) Bilder, "
            + "\(number(result.perSecond)) je Sekunde, \(memory.text), Metal-Texturen: \(result.metal)"
    }
    await context.attempt("Ohne Vorgabe") { try await measure(nil) }
    await context.attempt("Verlangt \(fourCC(facts.wantedFormat))") { try await measure(facts.wantedFormat) }
}

/// Which other pixel formats the decoder hands out. A step of its own: some of them take several times the memory of
/// the format the app wants. The report says which one is tried, in case the system ends the app over it.
private func tryFormats(_ url: URL, _ context: StepContext) async throws {
    let facts = try await clipFacts(url)
    var answers: [String] = []
    func write(_ last: [String] = []) {
        context.replaceLines(["Je 5 Bilder: " + (answers + last).joined(separator: "; ")])
    }
    for format in candidates where format != facts.wantedFormat {
        write(["\(fourCC(format)) wird probiert"])
        do {
            let result = try await decodeClip(url, format: format, limit: 5)
            let given = result.pixelFormat == format ? "ja" : "gibt \(fourCC(result.pixelFormat))"
            answers.append("\(fourCC(format)) \(given)")
        } catch { answers.append("\(fourCC(format)) nein (\(describe(error)))") }
    }
    write()
}

/// What the device says about itself.
public func deviceLines() -> [String] {
    let info = ProcessInfo.processInfo
    let decoders: [(String, CMVideoCodecType)] = [
        ("HEVC", kCMVideoCodecType_HEVC), ("H.264", kCMVideoCodecType_H264),
        ("ProRes 422 HQ", kCMVideoCodecType_AppleProRes422HQ), ("AV1", kCMVideoCodecType_AV1),
    ]
    return [
        "\(systemValue("hw.machine")), \(info.operatingSystemVersionString), "
            + "\(number(Double(info.physicalMemory) / 1_073_741_824)) GB Speicher, \(info.activeProcessorCount) Kerne",
        "Stromsparmodus \(info.isLowPowerModeEnabled ? "AN, die Werte sind zu niedrig" : "aus"), Wärme \(thermalWord())",
        "Hardware-Decoder: " + decoders.map { "\($0.0) \(VTIsHardwareDecodeSupported($0.1) ? "ja" : "nein")" }
            .joined(separator: ", "),
    ]
}

private func systemValue(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unbekannt" }
    var bytes = [UInt8](repeating: 0, count: size)
    guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "unbekannt" }
    return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
}
