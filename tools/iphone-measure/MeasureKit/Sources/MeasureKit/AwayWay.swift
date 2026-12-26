// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
@_spi(Measuring) import ReframeCore
import Synchronization

/// One way to do a part of the work of the app without Metal.
struct AwayWay: Sendable {
    enum Scaler: String, CaseIterable, Sendable {
        case decoder = "Decoder verkleinert selbst", transfer = "VTPixelTransferSession", vImage = "vImage", processor = "CPU mit den Gewichten von Metal"

        /// Nil if the decoder has done it already.
        func make() throws -> (any PictureScaler)? {
            switch self {
            case .decoder: nil
            case .transfer: try TransferScaler()
            case .vImage: VImageScaler()
            case .processor: ProcessorScaler()
            }
        }
    }

    /// What is written.
    enum Film: String, CaseIterable, Sendable {
        case proxy = "Vorschau", h264 = "Film", hevc = "Film-10bit"

        func spec(for source: ClipSpec) -> ClipSpec {
            switch self {
            case .proxy: ClipSpec(1920, 1920 * source.height / source.width, .h264, bits: 8, .c420, megabits: 10)
            case .h264: ClipSpec(1080, 1920, .h264, bits: 8, .c420, megabits: 12)
            case .hevc: ClipSpec(1080, 1920, .hevc, bits: 10, .c420, megabits: 10)
            }
        }

        /// The Proxy shows the whole picture. A film shows a slow movement, which lies between the pixels in both directions.
        func crop(_ frame: Int, of source: ClipSpec) -> Crop {
            if self == .proxy { return wholePicture }
            let height = 0.9, width = height * 9 / 16 * Double(source.height) / Double(source.width)
            return Crop(cx: 0.4 + 0.0003 * Double(frame), cy: 0.47 + 0.0001 * Double(frame), w: width, h: height)
        }

        /// Metal draws it as in the app.
        func metal(_ facts: SourceFacts, _ source: ClipSpec) throws -> MetalScaler {
            try MetalScaler(facts, to: spec(for: source).pixelFormat, isQuick: self == .proxy)
        }

        var ways: [Scaler] { self == .proxy ? [.decoder, .transfer, .vImage, .processor] : [.transfer, .processor] }
    }

    let source: ClipSpec
    /// Nil for decoding alone.
    let work: (film: Film, scaler: Scaler)?

    static func all(_ sources: [ClipSpec]) -> [AwayWay] {
        sources.flatMap { source in
            [AwayWay(source: source, work: nil)] + Film.allCases.flatMap { film in
                film.ways.map { AwayWay(source: source, work: (film, $0)) }
            }
        }
    }

    var id: String { "\(awayPrefix)\(source.id)-" + (work.map { "\($0.film.rawValue)-\($0.scaler)" } ?? "decode") }
    var title: String {
        let size = "\(source.width)x\(source.height)"
        guard let work else { return "Ohne GPU: \(size), nur dekodieren" }
        let target = work.film.spec(for: source)
        return "Ohne GPU: \(size) nach \(target.title), \(work.scaler.rawValue)"
    }
}

/// Counts the pictures of one way, and what they cost.
final class AwayMeter: Sendable {
    enum Part: Int { case decoder, scaling, encoder }

    private struct State {
        var frames = [0, 0], seconds = [0.0, 0.0]
        var parts = [0.0, 0.0, 0.0]
        var last: ContinuousClock.Instant?
        var longestGap = 0.0
        /// From the first counted picture to the last one.
        var processor: (start: Double, end: Double)?
        var distance: String?
        var failures: [String] = []
    }

    private let state = Mutex(State())
    private let phase: AppPhase

    init(_ phase: AppPhase) { self.phase = phase }

    /// The next picture comes after something that does not count.
    func pause() { state.withLock { $0.last = nil } }

    /// - Parameter parts: seconds for the decoder, scaling and the encoder.
    func count(_ parts: [Double]) {
        let place = phase.isInBackground ? 1 : 0, now = ContinuousClock.now, processor = processorSeconds()
        state.withLock { state in
            defer { state.last = now }
            state.processor = (state.processor?.start ?? processor, processor)
            guard let last = state.last else { return }
            let gap = (now - last) / .seconds(1)
            state.longestGap = max(state.longestGap, gap)
            state.frames[place] += 1
            // Longer than that, the app was suspended.
            state.seconds[place] += min(gap, 2)
            for index in parts.indices { state.parts[index] += parts[index] }
        }
    }

    func set(distance: String) { state.withLock { $0.distance = distance } }

    func fail(_ error: any Error, seconds: Double) {
        let place = phase.isInBackground ? "im Hintergrund" : "im Vordergrund"
        state.withLock { $0.failures.append("\(place) nach \($0.frames[0] + $0.frames[1]) Bildern und \(number(seconds)) s: \(describe(error))") }
    }

    var seconds: Double { state.withLock { $0.seconds[0] + $0.seconds[1] } }
    var frames: Int { state.withLock { $0.frames[0] + $0.frames[1] } }
    var failures: [String] { state.withLock { $0.failures } }

    var lines: [String] {
        state.withLock { state in
            var lines = zip(["Vorn", "Hinten"], zip(state.frames, state.seconds)).compactMap { place, value in
                value.0 > 0 ? "\(place): \(number(Double(value.0) / value.1)) Bilder je Sekunde (\(value.0) in \(number(value.1)) s)" : nil
            }
            let frames = Double(state.frames[0] + state.frames[1]), seconds = state.seconds[0] + state.seconds[1]
            if frames > 0, let processor = state.processor {
                let parts = state.parts
                let each = { (part: Part) in number(parts[part.rawValue] / frames * 1000) }
                let used = processor.end - processor.start
                lines.append("Je Bild (ms): warten auf Decoder \(each(.decoder)), Zeichnen \(each(.scaling)), Encoder \(each(.encoder)); "
                    + "CPU \(number(used / frames * 1000)), im Mittel \(number(used / seconds)) Kerne")
            }
            if state.longestGap > 2 { lines.append("Längste Pause \(number(state.longestGap)) s: angehalten oder überlastet") }
            if let distance = state.distance { lines.append(distance) }
            return lines
        }
    }
}

/// Seconds of all cores this app has used. What the coders do in other processes is not in it.
private func processorSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let seconds = { (time: timeval) in Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000 }
    return seconds(usage.ru_utime) + seconds(usage.ru_stime)
}

/// Where the test video of a source and the pictures of Metal lie.
struct AwayFiles: Sendable {
    /// The first pictures of the video are compared.
    static let compared = 3

    let folder: URL
    func clip(_ source: ClipSpec) -> URL { folder.appending(path: "away-\(source.id).mov") }
    func picture(_ source: ClipSpec, _ film: AwayWay.Film, _ frame: Int) -> URL {
        folder.appending(path: "away-\(source.id)-\(film.rawValue)-\(frame).raw")
    }
}

/// The pictures of a video, again and again. Decodes the next one while the last one is drawn.
private actor AwayFeed {
    struct Picture: @unchecked Sendable {
        let buffer: CVPixelBuffer
        /// In the video.
        let frame: Int
    }

    private let open: @Sendable () async throws -> FrameReader
    private var reader: FrameReader?

    init(_ url: URL, _ format: OSType, _ size: (width: Int, height: Int)?) {
        open = { try await FrameReader(url, format: format, size: size) }
    }

    func next() async throws -> Picture {
        for _ in 0..<2 {
            let reader = if let reader { reader } else { try await open() }
            self.reader = reader
            if let buffer = try autoreleasepool(invoking: { try reader.next() }) { return Picture(buffer: buffer, frame: reader.frames - 1) }
            self.reader = nil
        }
        throw MeasureError("Das Testvideo hat kein Bild")
    }

    func stop() {
        reader?.cancel()
        reader = nil
    }
}

extension AwayWay {
    private func feed(_ files: AwayFiles) -> AwayFeed {
        let target = work.map { $0.film.spec(for: source) }
        guard let target, work?.scaler == .decoder else { return AwayFeed(files.clip(source), source.pixelFormat, nil) }
        return AwayFeed(files.clip(source), target.pixelFormat, (target.width, target.height))
    }

    /// How far the first pictures are from those of Metal.
    func compare(_ files: AwayFiles) async throws -> String? {
        guard let work else { return nil }
        let scaler = try work.scaler.make(), pool = try makePool(work.film.spec(for: source)), feed = feed(files)
        var distances: [PictureDistance] = []
        do {
            for _ in 0..<AwayFiles.compared {
                let picture = try await feed.next()
                var result = picture.buffer
                if let scaler {
                    result = try makeBuffer(pool)
                    try autoreleasepool { try scaler.draw(picture.buffer, work.film.crop(picture.frame, of: source), into: result) }
                }
                let reference = try PictureValues(contentsOf: files.picture(source, work.film, picture.frame))
                distances.append(try PictureValues(result).distance(to: reference))
            }
        } catch {
            await feed.stop()
            throw error
        }
        await feed.stop()
        return "Abstand zu Metal in Stufen von 8 Bit: \(PictureDistance(of: distances).text)"
    }

    /// Works until `meter` has counted `seconds`.
    func run(_ files: AwayFiles, seconds: Double, _ meter: AwayMeter) async throws {
        let feed = feed(files), film = files.folder.appending(path: "away-out.mov")
        let scaler = try work?.scaler.make(), target = work.map { $0.film.spec(for: source) }
        let writer = try target.map { try MovieWriter($0, to: film) }
        do {
            var (picture, waited, written) = (try await feed.next(), 0.0, 0)
            meter.pause()
            while meter.seconds < seconds {
                try Task.checkCancellation()
                let current = picture
                // Opening the video again does not count.
                if current.frame == 0 { meter.pause() }
                async let following = feed.next()
                var scaling = 0.0, encoding = 0.0
                if let writer, let work {
                    var watch = Stopwatch(), buffer = current.buffer
                    if let scaler {
                        buffer = try await writer.newBuffer()
                        encoding = watch.seconds
                        watch = Stopwatch()
                        try autoreleasepool { try scaler.draw(current.buffer, work.film.crop(current.frame, of: source), into: buffer) }
                        scaling = watch.seconds
                        watch = Stopwatch()
                    }
                    try await writer.append(buffer, frame: written)
                    encoding += watch.seconds
                }
                written += 1
                let watch = Stopwatch()
                picture = try await following
                waited = watch.seconds
                meter.count([waited, scaling, encoding])
            }
            _ = try await writer?.finish()
        } catch {
            writer?.cancel()
            await feed.stop()
            throw error
        }
        await feed.stop()
        try? FileManager.default.removeItem(at: film)
    }
}
