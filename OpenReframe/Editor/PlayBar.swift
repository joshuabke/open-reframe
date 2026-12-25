// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Over the lower edge of the picture: play, the place in the Shot or in the whole video, and the scissors.
struct PlayBar: View {
    let editing: Editing
    let openScissors: () -> Void

    var body: some View {
        let project = editing.project.project
        let seconds = project.timeline.rate.seconds(of: editing.isAll ? project.range.count : editing.stretch.frames.count)
        HStack(spacing: 6) {
            HeaderButton(icon: editing.player.isPlaying ? .iconPause : .iconPlay, name: editing.player.isPlaying ? "Pause" : "Abspielen", action: editing.togglePlaying)
            Track(editing: editing).frame(height: 44)
            Text(verbatim: editing.isAll ? Texts.clock(seconds.rounded()) : Texts.length(seconds)).lettering(.time)
                .frame(minWidth: 32, alignment: .trailing)
                .accessibilityHidden(true)
            HeaderButton(icon: .iconScissors, name: "Shot teilen oder verbinden", action: openScissors).padding(.leading, -2)
        }
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 6, trailing: 2))
        .foregroundStyle(.overPicture)
        .background(LinearGradient(colors: [.clear, .stage.opacity(0.72)], startPoint: .top, endPoint: .bottom))
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Alone in its view, because it changes with every picture.
    private struct Track: View {
        let editing: Editing
        @GestureState private var isHeld = false

        var body: some View {
            let (stretch, rate) = (editing.stretch, editing.project.project.timeline.rate), frames = stretch.frames
            let done = editing.player.frame - frames.lowerBound
            let share = stretch.share * (frames.count > 1 ? min(max(Double(done) / Double(frames.count - 1), 0), 1) : 0)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.overPicture.opacity(0.38)).frame(width: stretch.share * space.size.width, height: 4)
                    if stretch.share < 1 { Unknown(start: stretch.share).stroke(.overPicture.opacity(0.38), style: StrokeStyle(lineWidth: 4, dash: [5, 5])) }
                    Capsule().fill(.overPicture).frame(width: share * space.size.width, height: 4)
                    if editing.isAll { Cuts(shots: editing.project.project.shots) }
                    Circle().fill(.overPicture).frame(width: 14, height: 14).shadow(color: .stage.opacity(0.5), radius: 1.5)
                        .offset(x: share * space.size.width - 7)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($isHeld) { _, isHeld, _ in isHeld = true }
                    .onChanged { editing.scrub(to: $0.location.x / space.size.width) })
            }
            // Also when the system takes the finger away.
            .onChange(of: isHeld) { if !isHeld { editing.endScrubbing() } }
            .accessibilityElement()
            .accessibilityLabel("Stelle im Video")
            .accessibilityValue("\(Texts.length(rate.seconds(of: done))) von \(Texts.length(rate.seconds(of: frames.count)))")
            .accessibilityAdjustableAction { editing.step(seconds: $0 == .increment ? 1 : -1) }
            .accessibilityIdentifier("position")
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

    private struct Cuts: View, Equatable {
        let shots: ShotList

        var body: some View {
            Canvas { context, size in
                for shot in shots.dropFirst() {
                    let x = size.width * Double(shot.start - shots.range.lowerBound) / Double(shots.range.count)
                    context.fill(Path(CGRect(x: x - 1, y: size.height / 2 - 2, width: 2.5, height: 4)), with: .style(.stage))
                }
            }
            .allowsHitTesting(false)
        }
    }
}
