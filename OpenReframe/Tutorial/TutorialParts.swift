// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// A still of the film, as high as its place. What is too wide lies outside.
struct FilmStill: View {
    let image: ImageResource
    /// 0 shows its left end, 1 its right.
    let position: Double
    var zoom = 1.0
    var anchor = UnitPoint.center

    init(_ image: ImageResource, position: Double, zoom: Double = 1, anchor: UnitPoint = .center) {
        (self.image, self.position, self.zoom, self.anchor) = (image, position, zoom, anchor)
    }

    /// With a Crop of 9:16 as its place.
    /// - Parameter left: of the Crop, as a share of the whole picture.
    init(_ image: ImageResource, left: Double, zoom: Double = 1, anchor: UnitPoint = .center) {
        self.init(image, position: left / (1 - Self.crop), zoom: zoom, anchor: anchor)
    }

    /// Width of the picture and its height, and the share of the width that a Crop of 9:16 has.
    static let ratio = 16.0 / 9
    static let crop = 9.0 / 16 / ratio

    var body: some View {
        GeometryReader { place in
            let (height, width) = (place.size.height, place.size.height * Self.ratio)
            Image(image).resizable()
                .frame(width: width, height: height)
                .scaleEffect(zoom, anchor: anchor)
                .offset(x: (place.size.width - width) * position)
        }
        .clipped()
    }
}

/// Where a finger is. It comes, taps or moves, and goes.
struct Finger: View {
    var opacity = 1.0
    var scale = 1.0

    var body: some View {
        Circle().fill(.overPicture.opacity(0.34))
            .overlay { Circle().strokeBorder(.overPicture.opacity(0.9), lineWidth: 2) }
            .frame(width: 44, height: 44)
            .shadow(color: .stage.opacity(0.4), radius: 3, y: 1)
            .scaleEffect(scale)
            .opacity(opacity)
    }

    /// A tap at a time of the round: half a second before it the finger begins to come, half a second later it is gone.
    static func tap(_ tap: Double, at moment: Moment) -> Finger {
        Finger(
            opacity: moment.value([tap - 0.5: 0, tap - 0.15: 1, tap + 0.2: 1, tap + 0.5: 0]),
            scale: moment.value([tap - 0.5: 1.4, tap - 0.15: 1.05, tap: 0.82, tap + 0.2: 1, tap + 0.5: 1.4])
        )
    }
}

/// The name of a button beside it or above it.
struct Callout: View {
    enum Side { case left, above, aboveAtTheEdge }

    let name: LocalizedStringKey
    var side = Side.left
    var ground: Color = .overPicture

    var body: some View {
        Text(name).lettering(.callout).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .foregroundStyle(.onFrame)
            .background(ground, in: .rect(cornerRadius: 9))
            .overlay(alignment: side == .left ? .trailing : side == .above ? .bottom : .bottomTrailing) {
                Tip().fill(ground).frame(width: 10, height: 5).rotationEffect(.degrees(side == .left ? -90 : 0))
                    .offset(x: side == .left ? 7.5 : side == .above ? 0 : -13, y: side == .left ? 0 : 5)
            }
    }

    private struct Tip: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.addLines([CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY)])
                path.closeSubpath()
            }
        }
    }
}

/// A button over the picture, as in the editor, with its name. Here it may lie on black, where its own ground is not seen.
struct NamedButton<Face: View>: View {
    let name: LocalizedStringKey
    @ViewBuilder let face: Face

    var body: some View {
        HStack(spacing: 6) {
            Callout(name: name)
            face
        }
    }
}

extension PictureButton {
    /// To look at only.
    init(shown icon: ImageResource, isOn: Bool = false) { self.init(icon: icon, isOn: isOn, ground: .raised) {} }
}
