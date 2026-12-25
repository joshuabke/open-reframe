// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The picture of a Shot in the target ratio, with its number and, if there is room, its length.
struct ShotTile: View {
    let project: OpenProject
    let frames: Range<Int>
    let framing: Framing
    let number: Int
    /// Its end is not found yet.
    var isOpen = false
    var showsLength = false
    /// Nil as long as Cuts are searched.
    var shot: Shot?

    private var length: Double { project.project.timeline.rate.seconds(of: frames.count) }

    var body: some View {
        // An element with a name stays in the tree for VoiceOver, even if it is hidden. So the open one gets none.
        if isOpen {
            tile.accessibilityHidden(true)
        } else {
            tile
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Shot \(number)")
                .accessibilityValue(value)
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 5) {
            ShotPicture(project: project, frames: frames, framing: framing)
                .overlay(alignment: .bottomLeading) {
                    if let sign = shot?.sign {
                        Icon(sign, size: 14).foregroundStyle(.overPicture).frame(width: 20, height: 20)
                            .background(.stage.opacity(0.6), in: .rect(cornerRadius: 5)).padding(3)
                    }
                }
                .overlay(alignment: .topTrailing) { if shot?.isUnsure == true { PenMark(kind: .unsure).padding(2) } }
            if !isOpen {
                HStack(spacing: 4) {
                    Text(verbatim: "\(number)").lettering(.shotNumber)
                    if showsLength {
                        Spacer(minLength: 0)
                        Text(verbatim: Texts.length(length)).lettering(.shotLength).foregroundStyle(.muted)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
    }

    private var value: Text {
        guard showsLength else { return Text(verbatim: "") }
        let length = Text(Duration.seconds(length), format: .units(allowed: [.minutes, .seconds], width: .wide, fractionalPart: .show(length: 1)))
        guard let signs = shot?.signsInWords, !signs.isEmpty else { return length }
        return length + Text(verbatim: ", " + signs)
    }
}

/// What is seen of a Shot, in the target ratio.
struct ShotPicture: View {
    let project: OpenProject
    let frames: Range<Int>
    let framing: Framing
    /// Of the whole picture, in pixels.
    var longSide = 800

    var body: some View {
        // The whole picture lies behind, moved and sized so that the Crop fills the tile.
        GeometryReader { tile in
            let formula = project.project.formula
            let crop = formula.crop(framing.path, zoom: framing.zoom, at: frames.count / 2, of: frames.count)
            let (width, height) = (tile.size.width / crop.w, tile.size.height / crop.h)
            StoredPicture(file: project.pictures.file(for: frames), version: project.picturesVersion, longSide: longSide)
                .frame(width: width, height: height)
                .offset(x: -(crop.cx - crop.w / 2) * width, y: -(crop.cy - crop.h / 2) * height)
        }
        .aspectRatio(project.project.targetRatio.value, contentMode: .fit)
        .background(.raised)
        .clipShape(.rect(cornerRadius: 4))
    }
}

/// A picture from the folder of a Project. It is read when it comes on screen and not on the main actor, and dropped when
/// it leaves the screen; as long as it is not there, nothing is shown.
struct StoredPicture: View {
    let file: URL
    /// Another one is a reason to look again.
    let version: Int
    /// In pixels.
    let longSide: Int
    /// Keeps its ratio and may be larger than its place. Otherwise it is stretched to it.
    var fills = false
    @State private var image: CGImage?

    private struct Key: Equatable {
        let file: URL
        let version: Int
    }

    var body: some View {
        ZStack {
            Color.clear
            if let image, fills {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else if let image {
                Image(decorative: image, scale: 1).resizable()
            }
        }
        .onChange(of: file) { image = nil }
        .onDisappear { image = nil }
        .task(id: Key(file: file, version: version)) {
            guard image == nil else { return }
            image = await ShotPictures.load(file, longSide: longSide)
        }
    }
}
