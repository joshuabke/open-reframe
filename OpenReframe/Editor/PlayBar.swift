// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Over the lower edge of the picture: play, and the place in the Shot or in the whole video. In a Movement the buttons
/// that set its ends lie at the ends of the bar.
struct PlayBar: View {
    let editing: Editing
    /// With another app's interface over the picture, the picture ends above the bar.
    static let height: CGFloat = 54

    var body: some View {
        let isOnMovement = editing.isOnMovement
        HStack(spacing: isOnMovement ? 0 : 6) {
            HeaderButton(icon: editing.player.isPlaying ? .iconPause : .iconPlay, name: editing.player.isPlaying ? "Pause" : "Abspielen", action: editing.togglePlaying)
            // When the video runs on into a Shot that is no Movement, they stay but can do nothing.
            if isOnMovement { EndButton(editing: editing, end: .start).disabled(!editing.isMovementOpen) }
            Track(editing: editing).frame(height: 44).padding(EdgeInsets(top: 0, leading: isOnMovement ? 10 : 2, bottom: 0, trailing: isOnMovement ? 10 : 0))
            if isOnMovement { EndButton(editing: editing, end: .end).disabled(!editing.isMovementOpen) }
        }
        .padding(EdgeInsets(top: 4, leading: isOnMovement ? 2 : 4, bottom: 6, trailing: isOnMovement ? 4 : 22))
        .frame(minHeight: Self.height)
        .foregroundStyle(.overPicture)
        .background {
            if editing.shownOverlay == nil {
                LinearGradient(colors: [.clear, .stage.opacity(0.72)], startPoint: .top, endPoint: .bottom)
            } else {
                Color.stage
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Alone in its view, because it changes with every picture.
    private struct Track: View {
        let editing: Editing
        @GestureState private var isHeld = false

        var body: some View {
            let (stretch, rate) = (editing.stretch, editing.project.project.timeline.rate), frames = stretch.frames
            let done = editing.player.frame - frames.lowerBound
            let isWhole = editing.showsWholeVideo, time = editing.timeOnBar
            let place = { (frame: Int) in
                stretch.share * (frames.count > 1 ? min(max(Double(frame - frames.lowerBound) / Double(frames.count - 1), 0), 1) : 0)
            }
            let share = place(editing.player.frame)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.overPicture.opacity(0.38)).frame(width: stretch.share * space.size.width, height: 4)
                    if stretch.share < 1 { Unknown(start: stretch.share).stroke(.overPicture.opacity(0.38), style: StrokeStyle(lineWidth: 4, dash: [5, 5])) }
                    if isWhole { ShotOnBar(shot: editing.shot.frames.clamped(to: frames), range: editing.shots.range).fill(.overPicture.opacity(0.42)) }
                    if let time {
                        let (first, last) = (place(time.lowerBound) * space.size.width, place(time.upperBound) * space.size.width)
                        Capsule().fill(.overPicture.opacity(0.8)).frame(width: last - first, height: 4).offset(x: first)
                        mark(.start, at: first)
                        mark(.end, at: last)
                    } else {
                        Capsule().fill(.overPicture).frame(width: share * space.size.width, height: 4)
                    }
                    if isWhole { Cuts(shots: editing.shots) }
                    if time == nil {
                        Circle().fill(.overPicture).frame(width: 14, height: 14).shadow(color: .stage.opacity(0.5), radius: 1.5)
                            .offset(x: share * space.size.width - 7)
                    } else {
                        // Smaller and with an edge, so that a mark below it is still seen.
                        Circle().fill(.overPicture).frame(width: 12, height: 12).padding(2).background(.stage, in: .circle)
                            .offset(x: share * space.size.width - 8)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($isHeld) { _, isHeld, _ in isHeld = true }
                    .onChanged { editing.scrub(to: $0.location.x / space.size.width, reach: 5 / space.size.width) })
            }
            // Also when the system takes the finger away.
            .onChange(of: isHeld) { if !isHeld { editing.endScrubbing() } }
            .accessibilityElement()
            .accessibilityLabel(isWhole ? "Stelle im Video" : "Stelle im Shot")
            .accessibilityValue("\(Texts.length(rate.seconds(of: done))) von \(Texts.length(rate.seconds(of: frames.count)))")
            .accessibilityAdjustableAction { editing.step(seconds: $0 == .increment ? 1 : -1) }
            .accessibilityIdentifier("position")
        }

        private func mark(_ end: Framing.End, at x: CGFloat) -> some View {
            RoundedRectangle(cornerRadius: 2).fill(end.colour).frame(width: 4, height: 18).offset(x: x - 2)
        }
    }

    /// What the search has not reached yet, to the end of the bar.
    private struct Unknown: Shape {
        /// 0 to 1.
        let start: Double

        func path(in bar: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: bar.width * start + 5, y: bar.midY))
                path.addLine(to: CGPoint(x: bar.maxX, y: bar.midY))
            }
        }
    }

    /// Where the Shot at the picture lies in the whole video. A short one is still seen.
    private struct ShotOnBar: Shape {
        let shot: Range<Int>
        let range: Range<Int>

        func path(in bar: CGRect) -> Path {
            let unit = bar.width / Double(range.count), width = max(3, unit * Double(shot.count))
            let start = min(unit * Double(shot.lowerBound - range.lowerBound), bar.width - width)
            return Path(roundedRect: CGRect(x: start, y: bar.midY - 4, width: width, height: 8), cornerRadius: 2)
        }
    }

    private struct Cuts: View, Equatable {
        let shots: ShotList

        var body: some View {
            Canvas { context, size in
                for x in shots.cutMarks(on: size.width) {
                    context.fill(Path(CGRect(x: x - 1, y: size.height / 2 - 2, width: 2.5, height: 4)), with: .style(.stage))
                }
            }
            .allowsHitTesting(false)
        }
    }
}
