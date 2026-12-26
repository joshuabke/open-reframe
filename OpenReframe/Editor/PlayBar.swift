// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Over the lower edge of the picture: play, the place in the Shot or in the whole video, and a button that switches
/// between the two and says how long what the bar shows is.
struct PlayBar: View {
    let editing: Editing
    /// With another app's interface over the picture, the picture ends above the bar.
    static let height: CGFloat = 54

    var body: some View {
        HStack(spacing: 6) {
            HeaderButton(icon: editing.player.isPlaying ? .iconPause : .iconPlay, name: editing.player.isPlaying ? "Pause" : "Abspielen", action: editing.togglePlaying)
            // Both ends belong to the Shot, so the bar runs over it as well. When the video runs on into a Shot without them,
            // the buttons stay but can do nothing.
            if editing.isOnMovement { EndButton(editing: editing, end: .start).disabled(!editing.isMovementOpen) }
            Track(editing: editing).frame(height: 44)
            if editing.isOnMovement {
                Group {
                    EndButton(editing: editing, end: .end)
                    HeaderButton(icon: .iconReverse, name: "Start und Ende tauschen", action: editing.reverse).padding(.trailing, -8)
                }
                .disabled(!editing.isMovementOpen)
            } else {
                switchButton
            }
        }
        .padding(EdgeInsets(top: 4, leading: 4, bottom: 6, trailing: 12))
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

    private var switchButton: some View {
        let (project, isWhole) = (editing.project.project, editing.showsWholeVideo)
        let seconds = project.timeline.rate.seconds(of: isWhole ? project.range.count : editing.stretch.frames.count)
        return Button(action: editing.switchBar) {
            HStack(spacing: 5) {
                Text(verbatim: isWhole ? Texts.clock(seconds.rounded()) : Texts.length(seconds)).lettering(.time)
                Icon(.iconSwitch, size: 14)
            }
            .padding(EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 8))
            .frame(minHeight: 32)
            .background(.stage.opacity(0.5), in: .rect(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.overPicture.opacity(0.34)) }
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityLabel(isWhole ? "Leiste zeigt das ganze Video, auf den Shot umschalten" : "Leiste zeigt den Shot, auf das ganze Video umschalten")
        .accessibilityIdentifier("bar-switch")
    }

    /// Alone in its view, because it changes with every picture.
    private struct Track: View {
        let editing: Editing
        @GestureState private var isHeld = false

        var body: some View {
            let (stretch, rate) = (editing.stretch, editing.project.project.timeline.rate), frames = stretch.frames
            let done = editing.player.frame - frames.lowerBound
            let isWhole = editing.showsWholeVideo && !editing.isOnMovement
            let share = stretch.share * (frames.count > 1 ? min(max(Double(done) / Double(frames.count - 1), 0), 1) : 0)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.overPicture.opacity(0.38)).frame(width: stretch.share * space.size.width, height: 4)
                    if stretch.share < 1 { Unknown(start: stretch.share).stroke(.overPicture.opacity(0.38), style: StrokeStyle(lineWidth: 4, dash: [5, 5])) }
                    if isWhole { ShotOnBar(shot: editing.shot.frames.clamped(to: frames), range: editing.shots.range).fill(.overPicture.opacity(0.42)) }
                    Capsule().fill(.overPicture).frame(width: share * space.size.width, height: 4)
                    if isWhole { Cuts(shots: editing.shots) }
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
            .accessibilityLabel(isWhole ? "Stelle im Video" : "Stelle im Shot")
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
