// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The picture of a Shot in the target ratio, with its number and its length.
struct ShotTile: View {
    let project: OpenProject
    let shot: Shot
    let number: Int
    var isPicked = false
    /// The others move and this one does not, because it was changed alone.
    var stays = false

    private var length: Double { project.project.timeline.rate.seconds(of: shot.frames.count) }

    var body: some View {
        tile
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Shot \(number)")
            .accessibilityValue(value)
    }

    private var tile: some View {
        #if DEBUG
        let _ = TestHooks.count("tiles")
        #endif
        return VStack(alignment: .leading, spacing: 5) {
            ShotPicture(project: project, frames: shot.frames, framing: shot.framing)
                .overlay(alignment: .bottomLeading) {
                    if let sign = shot.sign {
                        Icon(sign, size: 14).foregroundStyle(.overPicture).frame(width: 20, height: 20)
                            .background(.stage.opacity(0.6), in: .rect(cornerRadius: 5)).padding(3)
                    }
                }
                .overlay(alignment: .topTrailing) { if shot.isUnsure { PenMark(kind: .unsure).padding(2) } }
                .opacity(stays ? 0.42 : 1)
                .modifier(PickedPicture(isPicked: isPicked))
            HStack(spacing: 4) {
                Text(verbatim: "\(number)").lettering(.shotNumber)
                Spacer(minLength: 0)
                Text(verbatim: stays ? "bleibt" : Texts.length(length)).lettering(.shotLength).foregroundStyle(.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
    }

    private var value: Text {
        let length = Text(Duration.seconds(length), format: .units(allowed: [.minutes, .seconds], width: .wide, fractionalPart: .show(length: 1)))
        let signs = [shot.signsInWords, stays ? "bleibt" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return signs.isEmpty ? length : length + Text(verbatim: ", " + signs)
    }
}

/// The line around the picture of the Shot that is picked.
struct PickedPicture: ViewModifier {
    let isPicked: Bool

    func body(content: Content) -> some View {
        content.overlay { if isPicked { RoundedRectangle(cornerRadius: 7).inset(by: -3.25).stroke(.strong, lineWidth: 2.5) } }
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
            StoredPicture(file: project.pictures.file(for: project.framesOfPicture(frames)), version: project.picturesVersion, longSide: longSide)
                // Another Shot never shows the picture of this one.
                .id(frames.lowerBound)
                .frame(width: width, height: height)
                .offset(x: -(crop.cx - crop.w / 2) * width, y: -(crop.cy - crop.h / 2) * height)
        }
        .aspectRatio(project.project.targetRatio.value, contentMode: .fit)
        .background(.raised)
        .clipShape(.rect(cornerRadius: 4))
    }
}

/// A picture from the folder of a Project. It is read when it comes on screen and not on the main actor, and dropped when
/// it leaves the screen; as long as it is not there, the one before stays.
struct StoredPicture: View {
    let file: URL
    /// Another one is a reason to look again.
    let version: Int
    /// In pixels.
    let longSide: Int
    /// Keeps its ratio and may be larger than its place. Otherwise it is stretched to it.
    var fills = false
    @State private var shown: (file: URL, image: CGImage)?

    private struct Key: Equatable {
        let file: URL
        let version: Int
    }

    var body: some View {
        ZStack {
            Color.clear
            if let image = shown?.image {
                if fills { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { Image(decorative: image, scale: 1).resizable() }
            }
        }
        .onDisappear { shown = nil }
        .task(id: Key(file: file, version: version)) {
            guard shown?.file != file, let image = await ShotPictures.load(file, longSide: longSide) else { return }
            shown = (file, image)
            #if DEBUG
            TestHooks.count("pictures")
            #endif
        }
    }
}
