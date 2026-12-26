// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
@_spi(Measuring) import ReframeCore
import Synchronization

let awayPrefix = "away-"
private let preparationID = "\(awayPrefix)prepare"

/// What of the work of the app goes on in the background without the GPU, and how fast. The test asks the user to go to
/// the home screen, once more if the system ends the task, and does the rest in the foreground if there is no other way.
public final class Away: Sendable {
    /// What the app does for the test.
    public struct App: Sendable {
        let requestTime: @Sendable () async -> Grant<any BackgroundTime>
        let waitForTap: @Sendable () async -> Void
        let call: @Sendable (String?) -> Void

        /// - Parameter requestTime: asks the system for a task, while the app is on screen.
        /// - Parameter waitForTap: returns when the user has tapped a button.
        /// - Parameter call: shows large what the user has to do, or nothing any more.
        public init(
            requestTime: @escaping @Sendable () async -> Grant<any BackgroundTime>, waitForTap: @escaping @Sendable () async -> Void,
            call: @escaping @Sendable (String?) -> Void
        ) { (self.requestTime, self.waitForTap, self.call) = (requestTime, waitForTap, call) }
    }

    public static let title = "Open Reframe misst"
    static let goHome = "Jetzt zum Home-Bildschirm wechseln, bis die Dynamic Island fertig meldet"

    private struct State {
        var time: (any BackgroundTime)?
        var requests = 0
        /// Seconds every way gets, once that is settled.
        var share: Double?
        var ended = 0
    }

    private let state = Mutex(State())
    private let phase: AppPhase
    private let app: App
    private let options: MeasureOptions
    private let ways: [AwayWay]
    private let files: AwayFiles
    private let store: ReportStore

    public init(_ options: MeasureOptions, store: ReportStore, phase: AppPhase, app: App) {
        (self.options, self.store, self.phase, self.app) = (options, store, phase, app)
        ways = AwayWay.all(options.awaySources)
        files = AwayFiles(folder: options.workDirectory)
    }

    public var steps: [MeasureStep] {
        [MeasureStep(id: preparationID, title: "Ohne GPU: Vorbereitung und Aufgabe im Hintergrund") { try await self.prepare($0) }]
            + ways.enumerated().map { index, way in
                MeasureStep(id: way.id, title: way.title, needsForeground: false) { try await self.measure(way, index, $0) }
            }
    }

    /// Says in the Dynamic Island that everything is done, and gives the time back. The report is written by then.
    public func finish(stay: Double = 45) async {
        guard let time = state.withLock({ $0.time }) else { return app.call(nil) }
        time.report(1, of: 1)
        time.say("Fertig", "Die Messung ist abgeschlossen")
        let watch = Stopwatch()
        while phase.isInBackground, !time.isExpired, watch.seconds < stay { try? await Task.sleep(for: .milliseconds(500)) }
        app.call(nil)
        await time.finish()
    }

    // MARK: In the foreground

    private func prepare(_ context: StepContext) async throws {
        for source in options.awaySources {
            try await makeClip(source, frames: options.awayFrames, at: files.clip(source)) {
                context.progress("Testvideo \(source.width)x\(source.height), Bild \($0) von \(options.awayFrames)")
            }
            context.progress("Vergleichsbilder \(source.width)x\(source.height)")
            let facts = try await Source(url: files.clip(source)).facts
            for film in AwayWay.Film.allCases {
                let metal = try film.metal(facts, source), pool = try makePool(film.spec(for: source))
                let reader = try await FrameReader(files.clip(source), format: source.pixelFormat)
                defer { reader.cancel() }
                for frame in 0..<AwayFiles.compared {
                    try autoreleasepool {
                        guard let picture = try reader.next() else { throw MeasureError("Das Testvideo ist zu kurz") }
                        let result = try makeBuffer(pool)
                        try metal.draw(picture, film.crop(frame, of: source), into: result)
                        try PictureValues(result).write(to: files.picture(source, film, frame))
                        if frame == 0 { context.log(try timeDrawing(picture, film, source, metal, into: result)) }
                    }
                }
            }
            await context.note("VideoToolbox zwischen den Pixeln, \(source.width)x\(source.height)") { try await tryFractions(source, facts) }
        }
    }

    /// Every scaler alone, before the app leaves the screen: whether the background makes it slower.
    private func timeDrawing(
        _ picture: CVPixelBuffer, _ film: AwayWay.Film, _ source: ClipSpec, _ metal: MetalScaler, into result: CVPixelBuffer
    ) throws -> String {
        let crop = film.crop(0, of: source), repeats = options.awayRepeats
        let times = try ([("Metal", metal)] + film.ways.map { ($0.rawValue, try $0.make()) }).compactMap { name, scaler -> String? in
            guard let scaler else { return nil }
            try scaler.draw(picture, crop, into: result)
            let watch = Stopwatch()
            for _ in 0..<repeats { try autoreleasepool { try scaler.draw(picture, crop, into: result) } }
            return "\(name) \(number(watch.seconds / Double(repeats) * 1000))"
        }
        return "Zeichnen im Vordergrund (ms), \(source.width)x\(source.height) nach \(film.spec(for: source).title): \(times.joined(separator: ", "))"
    }

    /// Whether VideoToolbox can cut between two pixels: then the distance to Metal is the same wherever the Crop lies.
    private func tryFractions(_ source: ClipSpec, _ facts: SourceFacts) async throws -> String {
        let film = AwayWay.Film.hevc, metal = try film.metal(facts, source), transfer = try TransferScaler()
        let pool = try makePool(film.spec(for: source)), reader = try await FrameReader(files.clip(source), format: source.pixelFormat)
        defer { reader.cancel() }
        guard let picture = try reader.next() else { throw MeasureError("Das Testvideo ist zu kurz") }
        // Whole pixels, two at a time for the colour, and the size of the film: nothing is scaled, only moved.
        let left = Double(source.width / 4 * 2), top = Double(source.height / 40 * 2), target = film.spec(for: source)
        let answers = try [0, 0.25, 0.5, 1, 1.5, 2].map { shift in
            let (width, height) = (Double(target.width), Double(target.height))
            let crop = Crop(
                cx: (left + shift + width / 2) / Double(source.width), cy: (top + height / 2) / Double(source.height),
                w: width / Double(source.width), h: height / Double(source.height))
            let expected = try makeBuffer(pool), result = try makeBuffer(pool)
            try metal.draw(picture, crop, into: expected)
            try transfer.draw(picture, crop, into: result)
            let distance = try PictureValues(result).distance(to: PictureValues(expected))
            return "\(number(shift, 2)) Pixel: \(number(distance.planes[0].mean, 3)) und \(number(distance.planes[1].mean, 3))"
        }
        return "mittlerer Abstand zu Metal (Helligkeit und Farbe) bei \(answers.joined(separator: "; "))"
    }

    // MARK: In the background

    private func measure(_ way: AwayWay, _ index: Int, _ context: StepContext) async throws {
        guard FileManager.default.fileExists(atPath: files.clip(way.source).path) else { throw MeasureError("Kein Testvideo") }
        await makeSureToBeAway(context)
        let share = share(from: index), meter = AwayMeter(phase), files = files, isDone = Mutex(false)
        let place = "\(index + 1) von \(ways.count)"
        state.withLock { $0.time }?.say(Self.title, "Messung \(place)")

        // On its own, so that a coder that stands still for ever does not hold up the rest.
        let work = Task.detached(priority: .userInitiated) {
            defer { isDone.withLock { $0 = true } }
            let watch = Stopwatch()
            do { if let distance = try await way.compare(files) { meter.set(distance: distance) } } catch { meter.fail(error, seconds: watch.seconds) }
            // The coders may only stumble when the app leaves the screen or comes back.
            for attempt in 0..<3 where !Task.isCancelled && meter.seconds < share {
                if attempt > 0 { try? await Task.sleep(for: .seconds(1)) }
                do { try await way.run(files, seconds: share, meter) } catch { meter.fail(error, seconds: watch.seconds) }
            }
        }
        var active = 0.0, last = ContinuousClock.now, lastWrite = Stopwatch()
        while !isDone.withLock({ $0 }) {
            try? await Task.sleep(for: .milliseconds(options.awayTick))
            let now = ContinuousClock.now
            active += min((now - last) / .seconds(1), 2)
            last = now
            watchTime(context, "\(context.title), nach \(number(active)) s")
            let time = state.withLock { $0.time }
            time?.report(Double(index) + min(meter.seconds / share, 1), of: Double(ways.count))
            context.progress(phase.isInBackground ? "Läuft im Hintergrund" : way.title)
            if time != nil { app.call(phase.isInBackground ? nil : "Noch nicht fertig. " + Self.goHome) }
            // The system may end the app at any moment, so the state so far is kept.
            if lastWrite.seconds > 3 {
                context.replaceLines(meter.lines)
                lastWrite = Stopwatch()
            }
            if active > 3 * share + 30 {
                work.cancel()
                context.replaceLines(meter.lines)
                meter.failures.forEach(context.fail)
                throw MeasureError("Steht still, nach \(number(active, 0)) s aufgegeben")
            }
        }
        context.replaceLines(meter.lines)
        meter.failures.forEach(context.fail)
        if meter.frames == 0 { throw MeasureError("Kein Bild") }
    }

    /// Eight minutes for the whole run, the search included. What is left is shared.
    private func share(from index: Int) -> Double {
        let used = -(store.report?.started.timeIntervalSinceNow ?? 0), count = Double(ways.count - index)
        return state.withLock { state in
            if let share = state.share { return share }
            // Beginning and ending each way takes about a second and a half.
            let share = min(options.awaySeconds, max(options.awaySeconds / 2, (options.awayBudget - used) / count - 1.5))
            state.share = share
            return share
        }
    }

    /// Writes down once that the system has ended the task.
    private func watchTime(_ context: StepContext, _ when: String) {
        let isOver = state.withLock { state in
            guard let time = state.time, time.isExpired else { return false }
            state.time = nil
            state.ended += 1
            return true
        }
        if isOver { fail("Aufgabe beendet, vom System oder in der Dynamic Island: \(when)") }
    }

    private func log(_ line: String) { store.change(preparationID) { $0.lines.append(line) } }
    private func fail(_ text: String) {
        store.change(preparationID) {
            $0.failures.append(text)
            $0.state = .failed
        }
    }

    /// Asks for a task and for the home screen, unless a task is running. After that the app may be in the foreground all the
    /// same: then it is measured there, and the report says so.
    private func makeSureToBeAway(_ context: StepContext) async {
        watchTime(context, "vor \(context.title)")
        while state.withLock({ $0.time == nil && $0.requests < 3 }) {
            while phase.isInBackground {
                context.progress("Zurück in die App wechseln, dann geht es weiter")
                try? await Task.sleep(for: .milliseconds(options.awayTick))
            }
            let request = state.withLock {
                $0.requests += 1
                return $0.requests
            }
            var grant = await app.requestTime()
            if grant.time == nil, !phase.isInBackground {
                // The system may want to see that somebody asked for it.
                app.call(nil)
                await app.waitForTap()
                grant.failures.forEach { log("Abgelehnt: \($0)") }
                grant = await app.requestTime()
            }
            grant.lines.forEach { log($0) }
            grant.failures.forEach { fail($0) }
            guard let time = grant.time else { continue }
            state.withLock { $0.time = time }
            await waitForLeaving(time, context)
            log("Anfrage \(request): " + (phase.isInBackground ? "App verlassen" : "App nicht verlassen"))
            watchTime(context, "beim Wechsel zum Home-Bildschirm")
            // Nobody there: the rest is measured in the foreground, with the task as it is.
            if !phase.isInBackground, !time.isExpired { return }
        }
    }

    private func waitForLeaving(_ time: any BackgroundTime, _ context: StepContext) async {
        app.call(Self.goHome)
        context.progress(Self.goHome)
        let watch = Stopwatch()
        while !phase.isInBackground, !time.isExpired, watch.seconds < options.awayPatience {
            // A little progress, so that the system does not take the task for stuck.
            time.report(min(0.9, watch.seconds / options.awayPatience), of: Double(ways.count))
            try? await Task.sleep(for: .milliseconds(options.awayTick))
        }
        if phase.isInBackground { app.call(nil) }
        // The system takes a moment to put the app away, and stops what the coders were doing.
        try? await Task.sleep(for: .milliseconds(4 * options.awayTick))
    }
}
