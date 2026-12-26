// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// Instead of the header of the overview: what is moved, and the way back.
struct MovingHeader: View {
    let project: OpenProject
    let moving: Moving

    var body: some View {
        HeaderLine {
            HStack(spacing: 0) {
                button(.all, "Alle", UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16))
                button(.one, "Einzeln", UnevenRoundedRectangle(bottomTrailingRadius: 16, topTrailingRadius: 16))
            }
            .padding(.leading, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Was du verschiebst")
        } buttons: {
            HeaderButton(icon: .iconUndo, name: "Rückgängig", action: moving.undo).disabled(!project.canUndo)
            Pill(name: "Fertig", isMain: true, action: project.stopMoving)
        }
    }

    private func button(_ kind: Moving.Kind, _ name: LocalizedStringKey, _ shape: UnevenRoundedRectangle) -> some View {
        let isOn = moving.kind == kind
        return Button { moving.choose(kind) } label: {
            Text(name).lettering(isOn ? .chosenSwitched : .switched)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 32)
                .foregroundStyle(isOn ? .text : .muted)
                .background(isOn ? .raised : .panel, in: shape)
                .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Below the pictures: how it works, and the whole picture of the Shot that moves alone.
struct MovingPanel: View {
    let project: OpenProject
    let moving: Moving
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            switch moving.kind {
            case .all:
                row {
                    words(Text("Zieh irgendwo, alle gehen mit. Zwei Finger zoomen. Einzeln geänderte bleiben."))
                        .modifier(CropByVoice(name: "Ausschnitt aller Shots", zoom: moving.zoom, move: moving.move, zoomBy: moving.zoom(by:), reset: moving.resetZoom))
                        .accessibilityIdentifier("moving-all")
                    reset("Ausschnitte zurücksetzen")
                }
            case .one:
                let shot = Text("Shot\u{a0}\(moving.picked + 1)").font(Lettering.strongHelp.font(for: min(typeSize, .accessibility1))).foregroundStyle(.text)
                row {
                    words(Text("Zieh den Rahmen von \(shot). Tippe oben auf den nächsten."))
                    reset("Ausschnitt zurücksetzen")
                }
                WholePicture(project: project, moving: moving, shot: project.project.shots[moving.picked], width: width)
            }
        }
        .background(.ground)
        .overlay(alignment: .top) { Color.line.frame(height: 1) }
    }

    /// The words and the button beside them. Below them in large text, where the words need the whole width.
    private func row(@ViewBuilder content: () -> some View) -> some View {
        let layout = typeSize > .xLarge ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 12))
        return layout(content)
            .frame(minHeight: 50)
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 12))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func words(_ text: Text) -> some View {
        text.lettering(.help).foregroundStyle(.muted)
            // The list above gives way, not the words.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Puts back what is moved here.
    private func reset(_ name: LocalizedStringKey) -> some View {
        Button(action: moving.reset) {
            HStack(spacing: 6) {
                Icon(.iconReset, size: 18)
                Text("Zurücksetzen").lettering(.smallButton).lineLimit(1)
            }
            .fixedSize()
            .padding(EdgeInsets(top: 0, leading: 9, bottom: 0, trailing: 12))
            .frame(minHeight: 36)
            .foregroundStyle(.text)
            .background(.raised, in: .rect(cornerRadius: 12))
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .disabled(!moving.canReset)
        .opacity(moving.canReset ? 1 : 0.4)
        .accessibilityLabel(name)
    }
}

/// The whole picture of a Shot with the frame around its Crop. The frame follows the finger, wherever that is.
private struct WholePicture: View {
    let project: OpenProject
    let moving: Moving
    let shot: Shot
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
            name: "Ausschnitt von Shot \(moving.picked + 1)", zoom: moving.zoom, crop: crop, move: moving.move, zoomBy: moving.zoom(by:), reset: moving.resetZoom
        ))
        .accessibilityIdentifier("moving-one")
    }

    private var grip: some View {
        Image(.iconMove).resizable().frame(width: 20, height: 20).foregroundStyle(.frame).frame(width: 34, height: 34)
            .background(.onFrame.opacity(0.62), in: .circle)
            .overlay { Circle().inset(by: -0.75).stroke(.frame, lineWidth: 1.5) }
    }

    private var tag: some View {
        Text("Shot \(moving.picked + 1)").lettering(.pictureTag).foregroundStyle(.overPicture)
            // A small frame is narrower than these words.
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 7)
            .frame(minHeight: 22)
            .background(.stage.opacity(0.72), in: UnevenRoundedRectangle(bottomTrailingRadius: 7))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
