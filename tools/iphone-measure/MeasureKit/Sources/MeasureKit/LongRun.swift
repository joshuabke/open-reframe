// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import MeasureSupport

struct LongSample: Sendable {
    var frame: Int
    var seconds: Double
    /// Speed since the sample before.
    var perSecond: Double
    var memory: UInt64
    var heat: String

    var line: String {
        "Bild \(frame) nach \(minutes(seconds)): \(number(perSecond)) je Sekunde, \(megabytes(memory)), Wärme \(heat)"
    }
}

/// Decodes `clip` again and again until `frames` pictures are read, shrinks each on the GPU and writes the Proxy in
/// pieces of 300, as the app will. Nothing is kept: a piece is deleted as soon as it is complete. Ends early when the
/// iPhone gets critically hot: where that happens is an answer too, and going on would only wear it out.
func proxyRun(
    clip: URL, frames: Int, sampleEvery: Int, workDirectory: URL,
    heat: @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
    onSample: @Sendable (LongSample) -> Void
) async throws -> (samples: [LongSample], tooHot: Bool) {
    let pieceLength = 300
    let piece = workDirectory.appending(path: "proxy-piece.mov")
    let drawing = try Drawing()
    let watch = Stopwatch()
    var samples: [LongSample] = []
    var started = 0, written = 0, tooHot = false
    // The GPU works on up to three pictures while the next one is decoded.
    var pending: [Drawing.Pending] = []
    var writer: MovieWriter?
    defer { writer?.cancel() }

    func writeOldest() async throws {
        let picture = pending.removeFirst()
        try picture.wait()
        let current = try writer ?? MovieWriter(.proxy, to: piece, keyframeEvery: Int(ClipSpec.rate) / 2)
        writer = current
        try await current.append(picture.target, frame: written % pieceLength)
        written += 1
        if written % pieceLength == 0 { try await finishPiece() }
        if heat() == .critical { tooHot = true }
        if written % sampleEvery == 0 { takeSample() }
    }

    func finishPiece() async throws {
        _ = try await writer?.finish()
        writer = nil
        try? FileManager.default.removeItem(at: piece)
    }

    func takeSample() {
        let before = samples.last
        let seconds = watch.seconds
        let sample = LongSample(
            frame: written, seconds: seconds,
            perSecond: Double(written - (before?.frame ?? 0)) / (seconds - (before?.seconds ?? 0)),
            memory: MeasureFootprint(), heat: thermalWord(heat()))
        samples.append(sample)
        onSample(sample)
    }

    let pool = try makePool(.proxy)
    do {
        while started < frames && !tooHot {
            let reader = try await FrameReader(clip, format: ClipSpec.long.pixelFormat)
            defer { reader.cancel() }
            while started < frames, !tooHot, let next = try autoreleasepool(invoking: { () -> Drawing.Pending? in
                guard let source = try reader.next() else { return nil }
                return try drawing.startShrinking(source, into: makeBuffer(pool))
            }) {
                pending.append(next)
                started += 1
                if pending.count == 3 { try await writeOldest() }
            }
            if reader.frames == 0 { throw MeasureError("Das Testvideo ist leer") }
        }
        while !pending.isEmpty { try await writeOldest() }
        try await finishPiece()
        if written > samples.last?.frame ?? 0 { takeSample() }
    } catch {
        throw StoppedError(frames: written, underlying: (error as? StoppedError)?.underlying ?? error)
    }
    return (samples, tooHot)
}

func measureLongRun(_ options: MeasureOptions, _ context: StepContext) async throws {
    let clip = options.workDirectory.appending(path: "long.mov")
    defer { try? FileManager.default.removeItem(at: clip) }
    try await makeClip(.long, frames: options.longClipFrames, at: clip) {
        context.progress("Testvideo für den langen Lauf, Bild \($0) von \(options.longClipFrames)")
    }
    // Speed at the start only means something if the iPhone is not still warm from the steps before.
    var waited = 0
    while ProcessInfo.processInfo.thermalState != .nominal, waited < 600 {
        context.progress("Das iPhone kühlt ab, noch höchstens \((600 - waited) / 60 + 1) min")
        try await Task.sleep(for: .seconds(5))
        waited += 5
    }
    context.log("Quelle \(ClipSpec.long.title), \(options.longClipFrames) Bilder immer wieder, "
        + "Vorschau \(ClipSpec.proxy.title) in Stücken von 300. Ohne Suche nach Schnitten")
    context.log("Wärme beim Start: \(thermalWord())" + (waited > 0 ? ", nach \(waited) s Abkühlen" : ""))
    let (samples, tooHot) = try await proxyRun(
        clip: clip, frames: options.longFrames, sampleEvery: options.longClipFrames,
        workDirectory: options.workDirectory
    ) { sample in
        context.log(sample.line)
        context.progress("Langer Lauf, Bild \(sample.frame) von \(options.longFrames)")
    }
    guard let first = samples.first, let last = samples.last else { return }
    if tooHot { context.log("Bei Bild \(last.frame) beendet: Das iPhone war kritisch heiß") }
    let length = Double(last.frame) / Double(ClipSpec.rate)
    context.log("Zusammen: \(minutes(length)) Video in \(minutes(last.seconds)). "
        + "Am Anfang \(number(first.perSecond)) je Sekunde, am Ende \(number(last.perSecond)), "
        + "am langsamsten \(number(samples.map(\.perSecond).min()!))")
}
