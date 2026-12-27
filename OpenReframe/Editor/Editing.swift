// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import AVFoundation
import ReframeCore
import SwiftUI

/// The editor of an open Project: what is played, which Shot is looked at, and what the fingers do. The Shots themselves
/// are only in `OpenProject`.
@MainActor @Observable
final class Editing {
    enum Look { case finished, whole }

    /// What the user has to know right now, on top of the picture.
    enum Message: Equatable {
        case edge
        case soft(pixels: Int, wanted: Int)
        case unsure(String)
        /// The Movement does not go as far as it is stored.
        case limited(MovementLimit)
        /// A Movement is looked for.
        case searching
        /// What to do with the two boxes.
        case howToMove
        /// The video has caught up with the search.
        case waiting
    }

    let project: OpenProject
    let player: PreviewPlayer
    /// Large, and small in the corner while the Finished View is dragged.
    @ObservationIgnored let screens: (large: PreviewScreen, small: PreviewScreen)
    /// The picture on the screen. Its Crop always comes from its own frame number.
    @ObservationIgnored private(set) var picture: PreviewPicture?

    /// Movement remembers its own: it begins with the Whole View, where both ends are seen.
    private var looks = (still: Look.finished, movement: Look.whole)
    var look: Look {
        get { isOnMovement ? looks.movement : looks.still }
        set { if isOnMovement { looks.movement = newValue } else { looks.still = newValue } }
    }
    /// The Mode of the Shot that is looked at. While the video runs on into other Shots, nothing around the picture changes.
    var modeAround: Mode { isRunning ? startedIn.mode : mode }
    /// The Shot the user has picked, by its first frame. While the video runs it may be another one than `shot`.
    private var startedIn = (mode: Mode.manual, shot: 0)
    var isOnMovement: Bool { modeAround == .movement }
    /// A finger on the bar counts as well: it goes through other Shots, and the bar must not change under it.
    private var isRunning: Bool { player.isPlaying || scrubbing != nil }
    var isMovementOpen: Bool { isOnMovement && mode == .movement }
    /// One end of a Movement, and the frame its Shot starts with. See `end`.
    var picked: (end: Framing.End, shot: Int)?
    /// The user knows by now how it works.
    var hasMovedEnds = false
    /// The app whose interface the user wants to see over the picture.
    var overlay = Settings.overlay { didSet { Settings.overlay = overlay } }
    /// The bar runs over the whole video, not only over the Shot. That stays when another Shot is picked.
    private(set) var showsWholeVideo = false
    /// The Shot of the frame that is seen.
    private(set) var index = 0
    private(set) var isRepeating = false
    private(set) var isDragging = false
    private(set) var isZooming = false
    private(set) var isHeldBack = false
    /// The frames that can be seen: the Range, or its beginning as long as the search is running.
    private(set) var there: Range<Int>

    /// The Crop a gesture began with, and the frame its Shot starts with. The index of the Shot may change when Cuts are found.
    @ObservationIgnored private var start: (crop: Crop, held: Crop, shot: Int, end: Framing.End?)?
    /// Something else was done while the finger was down. What it still does counts for nothing until it is lifted.
    @ObservationIgnored private var isDropped = false
    /// What the bar runs over while a finger is on it, and whether it goes on afterwards.
    private var scrubbing: (stretch: Stretch, wasPlaying: Bool)?
    @ObservationIgnored private var starting: Task<Void, Never>?

    init(_ project: OpenProject, _ film: PreviewFilm) throws {
        self.project = project
        there = film.range
        screens = (try PreviewScreen(film), try PreviewScreen(film))
        player = PreviewPlayer(film)
    }

    func close() {
        starting?.cancel()
        player.close()
        PlayerSound.end()
    }

    var shots: ShotList { project.project.shots }
    var shot: Shot { shots[min(index, shots.count - 1)] }

    /// Only over what will be the film, and only in the shape these apps are made for.
    var canShowOverlay: Bool { look == .finished && AppOverlay.isPossible(in: project.project.targetRatio) }
    var shownOverlay: AppOverlay? { canShowOverlay ? overlay : nil }

    // MARK: The search behind

    /// There are more Shots, or the last one has another end.
    func shotsChanged() { follow() }

    /// More of the video can be seen. What it played or showed goes on.
    func grow(to film: PreviewFilm) {
        player.grow(to: film)
        there = player.film.range
        follow()
    }

    /// Something is seen that has to move smoothly.
    var needsDecoder: Bool { player.isPlaying || isDragging || scrubbing != nil }

    // MARK: Playing

    /// - Returns: whether there is a new picture to draw.
    func takePicture(at time: CFTimeInterval) -> Bool {
        guard let next = player.nextPicture(at: time) else { return false }
        picture = next
        follow()
        return true
    }

    /// The Shot follows the frame, also after the Shots became others.
    private func follow() {
        // The search may be a frame behind the pictures, see `ShotList.adding`.
        var now = shots.index(at: player.frame) ?? shots.count - 1
        if let start, let held = shots.index(at: start.shot), held != now {
            // A Cut was found in the Shot the finger holds, in front of the frame that is seen. The finger keeps its Shot.
            now = held
            if !player.isPlaying { player.show(shots[held].end - 1) }
        }
        if now != index { index = now }
        project.autoframing.stopMovementSearch(unlessIn: shot.frames)
        if !isRunning { seeMode() }
        // While a finger holds a Shot, the video does not run out of it.
        let repeated = isRepeating || isDragging ? shots[now].frames : nil
        if player.repeated != repeated { player.repeated = repeated }
    }

    private func seeMode() { if startedIn != (mode, shot.start) { startedIn = (mode, shot.start) } }

    /// Autoframe has changed Shots, maybe the picked one while the video plays, here or already in the next Shot. Under a
    /// finger on the bar nothing changes.
    func suggested() {
        guard scrubbing == nil, let index = shots.index(at: startedIn.shot), shots[index].mode != startedIn.mode else { return }
        startedIn.mode = shots[index].mode
    }

    func togglePlaying() { if player.isPlaying { pause() } else { play() } }

    /// The system may take a moment to make room for the sound. Whoever pauses meanwhile hears nothing.
    func play() {
        starting?.cancel()
        // Whoever has just placed an end wants to see the whole Movement.
        if end != nil { player.show(shot.start) }
        picked = nil
        seeMode()
        starting = Task {
            await PlayerSound.begin()
            if !Task.isCancelled { player.play() }
        }
    }

    func pause() {
        starting?.cancel()
        player.pause()
    }

    func setRepeating(_ isOn: Bool) {
        isRepeating = isOn
        follow()
    }

    func switchBar() {
        // A finger that is still on it goes on with the other one.
        endScrubbing()
        showsWholeVideo.toggle()
    }

    /// What the bar runs over: the Shot, or everything.
    struct Stretch {
        /// Those that can be seen.
        var frames: Range<Int>
        /// They take so much of the bar, 0 to 1. The rest stands for what the search has not reached.
        var share = 1.0
    }

    var stretch: Stretch {
        if let scrubbing { return scrubbing.stretch }
        if showsWholeVideo { return Stretch(frames: there, share: Double(there.count) / Double(shots.range.count)) }
        let frames = shot.frames.clamped(to: there)
        // Nobody knows how long the last Shot will be.
        return Stretch(frames: frames, share: shot.end >= there.upperBound && there.upperBound < shots.range.upperBound ? 0.78 : 1)
    }

    /// - Parameter position: on the bar, 0 to 1.
    /// - Parameter reach: a share of the bar. So close to a mark of the Movement it goes there, see `snapped`.
    func scrub(to position: Double, reach: Double) {
        if scrubbing == nil {
            // What is held under the finger is what is seen now. The video may have run to its end in another Shot, and
            // Autoframe may have changed this one.
            if !player.isPlaying { seeMode() }
            (scrubbing, picked) = ((stretch, player.isPlaying), nil)
        }
        let stretch = stretch
        let last = Double(stretch.frames.count - 1)
        var frame = stretch.frames.lowerBound + Int((min(max(position / stretch.share, 0), 1) * last).rounded())
        if let time = timeOnBar { frame = time.snapped(frame, within: reach / stretch.share * last, at: project.project.timeline.rate) }
        player.show(frame)
        follow()
    }

    /// From the start to the end of the Movement, if the bar shows it. On the whole video both would lie on one spot.
    var timeOnBar: ClosedRange<Int>? { isMovementOpen && !showsWholeVideo ? shot.time(with: project.project.formula) : nil }

    func endScrubbing() {
        guard let last = scrubbing else { return }
        scrubbing = nil
        if last.wasPlaying { player.play() } else { seeMode() }
    }

    func step(seconds: Int) {
        let (frames, way) = (stretch.frames, Double(seconds) * project.project.timeline.rate.framesPerSecond)
        show(min(max(player.frame + Int(way.rounded()), frames.lowerBound), frames.upperBound - 1))
    }

    private func show(_ frame: Int) {
        picked = nil
        let wasPlaying = player.isPlaying
        player.show(frame)
        follow()
        if wasPlaying { player.play() }
    }

    // MARK: Which Shot

    func select(_ index: Int) {
        guard shots.indices.contains(index), there.contains(shots[index].start) else {
            if project.isUnfinished { project.notice.say("So weit ist die Suche noch nicht.") }
            return
        }
        dropDragging()
        show(shots[index].start)
    }

    // MARK: Fingers

    /// - Parameter way: all of it since the gesture began.
    /// - Parameter size: of the picture on the screen.
    /// - Parameter box: of a Movement, the one the first finger came down in. Two fingers do not pick one.
    func drag(_ way: Fingers.Way, isZooming: Bool, over size: CGSize, on box: Framing.End? = nil) {
        guard !isDropped, size.width > 0, size.height > 0 else { return }
        let project = project.project, formula = project.formula
        if start == nil {
            if isMovementOpen, look == .whole, !isZooming, box != end { pick(box) }
            start = (project.crop(at: player.frame), held(of: end), shot.start, end)
            if mode == .movement {
                hasMovedEnds = true
                // What it finds would come too late.
                if isMovementSearched { self.project.autoframing.cancel() }
            }
            isDragging = true
            follow()
        }
        guard let start else { return }
        var way = (x: way.x / size.width, y: way.y / size.height, scale: way.scale)
        if look == .finished { (way.x, way.y) = start.crop.shift(draggingPictureX: way.x, y: way.y) }
        self.project.gesture { shots in
            let index = shots.index(at: start.shot) ?? 0
            return shots.dragged(index, x: way.x, y: way.y, of: start.end, with: formula).pinched(index, by: way.scale, of: start.end)
        }
        if self.isZooming != isZooming { self.isZooming = isZooming }
        let isHeldBack = !isZooming && held(of: start.end).isHeldBack(from: start.held, x: way.x, y: way.y)
        if self.isHeldBack != isHeldBack { self.isHeldBack = isHeldBack }
    }

    /// The Crop that stops at the edge. Both ends of a Movement stop together, so one of them is enough.
    private func held(of end: Framing.End?) -> Crop {
        project.project.formula.effective(shot.framing.path[end ?? .start], zoom: shot.framing.zoom)
    }

    /// All fingers are lifted.
    func endDragging() {
        finishDragging()
        isDropped = false
    }

    /// Before anything else is done: another finger may have picked another Shot, and the one that is still down must
    /// not go on with the old one.
    func dropDragging() {
        guard start != nil else { return }
        finishDragging()
        isDropped = true
    }

    private func finishDragging() {
        guard start != nil else { return }
        start = nil
        (isDragging, isZooming, isHeldBack) = (false, false, false)
        project.endGesture()
        follow()
    }

    /// Without fingers on the picture, for VoiceOver.
    func move(x: Double, y: Double) {
        let formula = project.project.formula
        change { [index, end] in $0.dragged(index, x: x, y: y, of: end, with: formula) }
    }

    func zoom(by step: Double) {
        let zoom = min(max(zoom + step, 1), Framing.highestZoom)
        change { [index, end] in $0.zoomed(index, to: zoom, of: end) }
    }

    /// Of the picked end, if there is one.
    var zoom: Double { shot.framing.zoomValue(of: end) }

    func resetZoom() {
        guard abs(zoom - 1) > 0.001 else { return }
        change { [index, end] in $0.zoomed(index, to: 1, of: end) }
        say("Zoom zurückgesetzt")
    }

    var message: Message? {
        if isHeldBack { return .edge }
        if player.isWaiting { return .waiting }
        // Whoever plays the video with the interface of another app wants to see its lines of text, which are there.
        if player.isPlaying, shownOverlay != nil { return nil }
        if shot.isUnsure { return isDragging ? nil : .unsure(shot.doubtInWords) }
        if let limit = shot.movementLimit(with: project.project.formula) { return .limited(limit) }
        if isMovementSearched, mode == .movement { return .searching }
        if isMovementOpen, look == .whole, !hasMovedEnds { return .howToMove }
        let (pixels, wanted) = (project.project.pixelsAcross(shot, at: end), project.project.film(.social).width)
        return pixels < wanted && zoom > 1.05 ? .soft(pixels: pixels, wanted: wanted) : nil
    }

    // MARK: Edits

    func change(_ edit: (ShotList) -> ShotList) {
        dropDragging()
        project.edit(edit)
        follow()
        seeMode()
    }

    func undo() { goBack(project.undo) }
    func redo() { goBack(project.redo) }

    /// Nobody understands a step that changes something out of sight, so the picture goes there.
    private func goBack(_ step: () -> Void) {
        dropDragging()
        let old = shots
        step()
        if let changed = shots.changedShot(since: old, near: player.frame), !shots[changed].frames.contains(player.frame) {
            show(shots[changed].start)
        }
        // Here nothing shows the Groups.
        if shots != old, shots.changedShot(since: old, near: player.frame) == nil { say("Das betraf nur die Gruppen in der Übersicht.") }
        follow()
        seeMode()
    }

    func copyPrevious() { change { [index, formula = project.project.formula] in $0.likePrevious(index, with: formula) } }

    /// There is something to put back.
    var canCentre: Bool { shots.centred(index) != shots }

    func centre() {
        project.autoframing.stop(for: shot.frames)
        change { [index] in $0.centred(index) }
        say("Ausschnitt zurückgesetzt")
    }

    func split(at frame: Int) {
        change { $0.split(at: frame) }
        show(frame)
        say("Geteilt. Shot \(index + 1) beginnt hier.")
    }

    func joinWithNext() {
        change { [index] in $0.joinedWithNext(index) }
        show(shot.start)
        say("Mit dem nächsten Shot verbunden.")
    }

    func joinWithPrevious() {
        change { [index] in $0.joinedWithPrevious(index) }
        show(shot.start)
        say("Mit dem vorherigen Shot verbunden.")
    }

    func say(_ text: String) { project.notice.say(text) }
}

/// The app is heard with the ringer switched off, like every video. Other apps go on playing until something is played
/// here. None of this happens on the main actor: the system may take its time.
enum PlayerSound {
    nonisolated static func begin() async {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    /// Others may go on.
    nonisolated static func end() {
        Task.detached(priority: .utility) { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
}
