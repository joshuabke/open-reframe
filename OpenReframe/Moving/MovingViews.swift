// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Below the Shots while they move: what else can be done with them, and in "Einzeln" the whole picture of one.
struct MovingPanel: View {
    let project: OpenProject
    let width: CGFloat

    var body: some View {
        let overview = project.overview, moving = overview.moving, count = overview.picked.count
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if overview.kind == .similar {
                    SmallButton(icon: .iconSort, name: "Umordnen", action: overview.startSorting).disabled(overview.targets.isEmpty || !overview.hasTarget)
                }
                Group {
                    if overview.kind != .single, overview.hasTarget {
                        // Fingers are in the pictures. VoiceOver has them here.
                        Color.clear
                            .modifier(CropByVoice(
                                name: overview.kind == .all ? "Ausschnitt aller Shots" : count == 1 ? "Ausschnitt von 1 Shot" : "Ausschnitt von \(count) Shots",
                                zoom: moving.zoom, move: moving.move, zoomBy: moving.zoom(by:), reset: moving.resetZoom
                            ))
                            .accessibilityIdentifier("moving-all")
                    } else {
                        Color.clear
                    }
                }
                .frame(minWidth: 8, maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                SmallButton(icon: .iconReset, name: "Zurücksetzen", action: overview.reset).disabled(!overview.canReset)
            }
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .frame(minHeight: 60)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            if overview.kind == .single, let index = overview.shown {
                WholePicture(project: project, moving: moving, shot: project.project.shots[index], number: index + 1, others: count - 1, width: width)
            }
        }
        .background(.ground)
        .overlay(alignment: .top) { Color.line.frame(height: 1) }
    }
}

/// A button among others, as wide as its name.
struct SmallButton: View {
    let icon: ImageResource
    let name: LocalizedStringKey
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Icon(icon, size: 18)
                Text(name).lettering(.smallButton).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 12))
            .frame(minHeight: 36)
            .foregroundStyle(.text)
            .background(.raised, in: .rect(cornerRadius: 12))
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .opacity(isEnabled ? 1 : 0.4)
        .layoutPriority(1)
    }
}

/// The whole picture of a Shot with the frame around its Crop. The frame follows the finger, wherever that is.
private struct WholePicture: View {
    let project: OpenProject
    let moving: Moving
    let shot: Shot
    let number: Int
    /// How many others move by the same amount.
    let others: Int
    /// Of the screen.
    let width: CGFloat

    var body: some View {
        let (crop, ratio) = (shot.cropOfPicture(with: project.project.formula), project.project.source.aspectRatio)
        // Something of the list is left, also above the picture of a tall video.
        let height = min(width / ratio, 300)
        GeometryReader { space in
            let all = CGRect(origin: .zero, size: space.size)
            let hole = CGRect(
                x: (crop.cx - crop.w / 2) * all.width, y: (crop.cy - crop.h / 2) * all.height, width: crop.w * all.width, height: crop.h * all.height
            )
            ZStack(alignment: .topLeading) {
                StoredPicture(file: project.pictures.file(for: project.framesOfPicture(shot.frames)), version: project.picturesVersion, longSide: 800)
                    // Another Shot never shows the picture of this one.
                    .id(shot.start)
                Path { path in
                    path.addRect(all)
                    path.addRect(hole)
                }
                .fill(.stage.opacity(0.62), style: FillStyle(eoFill: true))
                Rectangle().strokeBorder(.frame, lineWidth: 2)
                    .overlay(alignment: .topLeading) { tag }
                    .frame(width: hole.width, height: hole.height)
                    .offset(x: hole.minX, y: hole.minY)
                grip.position(x: hole.midX, y: hole.midY)
                FingersView(moving: moving, isOnList: false)
            }
        }
        .frame(width: height * ratio, height: height)
        .frame(maxWidth: .infinity)
        .background(.stage, ignoresSafeAreaEdges: [])
        .modifier(CropByVoice(
            name: others == 0 ? "Ausschnitt von Shot \(number)" : "Ausschnitt von Shot \(number) und \(others) weiteren", zoom: moving.zoom, crop: crop, move: moving.move, zoomBy: moving.zoom(by:), reset: moving.resetZoom
        ))
        .accessibilityIdentifier("moving-one")
    }

    private var grip: some View {
        Image(.iconMove).resizable().frame(width: 20, height: 20).foregroundStyle(.frame).frame(width: 34, height: 34)
            .background(.onFrame.opacity(0.62), in: .circle)
            .overlay { Circle().inset(by: -0.75).stroke(.frame, lineWidth: 1.5) }
    }

    private var tag: some View {
        Text("Shot \(number)").lettering(.pictureTag).foregroundStyle(.overPicture)
            // A small frame is narrower than these words.
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 7)
            .frame(minHeight: 22)
            .background(.stage.opacity(0.72), in: UnevenRoundedRectangle(bottomTrailingRadius: 7))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
