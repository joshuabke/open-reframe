// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// All Shots in one row, "Alle" first, with an arrow at each end. Only the tiles on screen have their pictures.
struct ShotStrip: View {
    let project: OpenProject
    let editing: Editing
    /// By a finger, or it still rolls on. Then it does not go to the Shot that is played.
    @State private var isPushed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Of "Alle", in front of all numbers.
    private static let all = -1

    var body: some View {
        let (shots, tile) = (project.project.shots, Self.tile(project.project.targetRatio))
        let selected = editing.isAll ? Self.all : editing.index
        HStack(spacing: 0) {
            arrow(.iconLeft, "Vorheriger Shot") { editing.select(editing.index - 1) }
                .disabled(editing.isAll || editing.index == 0)
            ScrollViewReader { strip in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 8) {
                        all(tile).id(Self.all).padding(.trailing, 3)
                        ForEach(Array(shots.enumerated()), id: \.offset) { index, shot in
                            Button { editing.select(index) } label: {
                                picture(shot, number: index + 1).frame(width: tile.width, height: tile.height)
                                    .modifier(Selection(isOn: index == selected))
                            }
                            .buttonStyle(.tap)
                            .accessibilityLabel("Shot \(index + 1)")
                            .accessibilityValue(Text(verbatim: shot.signsInWords))
                            .accessibilityAddTraits(index == selected ? .isSelected : [])
                        }
                    }
                    .padding(EdgeInsets(top: 5, leading: 5, bottom: 9, trailing: 24))
                }
                .scrollIndicators(.hidden)
                .onAppear { strip.scrollTo(selected, anchor: Self.anchor) }
                .onScrollPhaseChange { _, phase in isPushed = [.tracking, .interacting, .decelerating].contains(phase) }
                .onChange(of: selected) {
                    guard !isPushed else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { strip.scrollTo(selected, anchor: Self.anchor) }
                }
            }
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                }
            }
            // Outside of the row, so that it is always seen and nothing moves when Shots are added.
            if project.isUnfinished {
                SearchTile(project: project).frame(width: max(tile.width, 42), height: tile.height).padding(EdgeInsets(top: 5, leading: 2, bottom: 9, trailing: 0))
            }
            arrow(.iconRight, "Nächster Shot") { editing.select(editing.isAll ? 0 : editing.index + 1) }
                .disabled(!editing.isAll && editing.index == shots.count - 1 && !project.isUnfinished)
        }
        .frame(height: tile.height + 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Shots")
    }

    private static let anchor = UnitPoint(x: 0.4, y: 0.5)

    /// 42 by 75 points in 9:16, and about as large in every other ratio. Very long ones lie in a tile that is less long.
    private static func tile(_ ratio: TargetRatio) -> CGSize {
        let ratio = min(max(ratio.value, 0.4), 2.5), width = 42 * (ratio * 16 / 9).squareRoot()
        return CGSize(width: width.rounded(), height: (width / ratio).rounded())
    }

    private func picture(_ shot: Shot, number: Int) -> some View {
        ShotPicture(project: project, frames: shot.frames, framing: shot.framing, longSide: 400)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .stage.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 26)
                    .clipShape(.rect(cornerRadius: 4))
            }
            .overlay(alignment: .bottomTrailing) {
                Text(verbatim: "\(number)").lettering(.stripNumber).foregroundStyle(.overPicture).shadow(color: .stage, radius: 1.5).padding(4)
            }
            .overlay(alignment: .bottomLeading) {
                if let sign = shot.sign { Icon(sign, size: 14).foregroundStyle(.overPicture).padding(3) }
            }
            .overlay(alignment: .topTrailing) { if shot.isUnsure { PenMark(kind: .unsure, size: 19).padding(2) } }
    }

    private func all(_ tile: CGSize) -> some View {
        Button(action: editing.selectAll) {
            VStack(spacing: 5) {
                Icon(.iconAll)
                Text("Alle").lettering(.stripAll)
            }
            .minimumScaleFactor(0.7)
            .frame(width: max(tile.width, 42), height: tile.height)
            .background(.raised, in: .rect(cornerRadius: 4))
            .modifier(Selection(isOn: editing.isAll))
        }
        .buttonStyle(.tap)
        .accessibilityLabel("Alle Shots zusammen")
        .accessibilityAddTraits(editing.isAll ? .isSelected : [])
    }

    private struct Selection: ViewModifier {
        let isOn: Bool

        func body(content: Content) -> some View {
            content.overlay { if isOn { RoundedRectangle(cornerRadius: 7).inset(by: -3.25).stroke(.strong, lineWidth: 2.5) } }
        }
    }

    private func arrow(_ icon: ImageResource, _ name: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Arrow(icon: icon) {
            isPushed = false
            action()
        }
        .accessibilityLabel(name)
    }

    private struct Arrow: View {
        let icon: ImageResource
        let action: () -> Void
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            Button(action: action) { Icon(icon, size: 18).foregroundStyle(.muted).frame(width: 30).frame(maxHeight: .infinity) }
                .buttonStyle(.tap)
                .opacity(isEnabled ? 1 : 0.3)
        }
    }
}
