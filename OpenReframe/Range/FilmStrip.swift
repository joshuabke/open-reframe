// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The whole video as a strip, with two handles around the picked part.
struct FilmStrip: View {
    @Binding var pick: RangePick
    /// By place in the strip. They come one after the other.
    let pictures: [Int: CGImage]
    let count: Int
    let moved: (RangePick.Edge) -> Void
    /// The edge the finger holds, and how far from it the finger is.
    @State private var grip: (edge: RangePick.Edge, offset: CGFloat)?

    private static let handle: CGFloat = 16
    /// What VoiceOver finds of a handle is wider than what is seen.
    private static let reach: CGFloat = 44

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let left = place(of: pick.range.lowerBound, width), right = place(of: pick.range.upperBound, width)
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(0 ..< count, id: \.self) { index in
                        Color.raised.overlay {
                            if let picture = pictures[index] { Image(decorative: picture, scale: 1).resizable().scaledToFill() }
                        }
                        .clipped()
                    }
                }
                .overlay(alignment: .leading) { Color.stage.opacity(0.68).frame(width: left) }
                .overlay(alignment: .trailing) { Color.stage.opacity(0.68).frame(width: width - right) }
                .clipShape(.rect(cornerRadius: 6))
                VStack {
                    Rectangle().frame(height: 3)
                    Spacer()
                    Rectangle().frame(height: 3)
                }
                .foregroundStyle(.frame)
                .frame(width: right - left)
                .padding(.vertical, -3)
                .offset(x: left)
                handle(.start).offset(x: left - (Self.reach + Self.handle) / 2)
                handle(.end).offset(x: right - (Self.reach - Self.handle) / 2)
            }
            .contentShape(.rect.inset(by: -26))
            .gesture(drag(width, left, right))
        }
        .frame(height: 64)
    }

    private func place(of frame: Int, _ width: CGFloat) -> CGFloat { width * CGFloat(frame) / CGFloat(pick.length) }

    private func handle(_ edge: RangePick.Edge) -> some View {
        let corners = edge == .start ? RectangleCornerRadii(topLeading: 8, bottomLeading: 8) : RectangleCornerRadii(bottomTrailing: 8, topTrailing: 8)
        return UnevenRoundedRectangle(cornerRadii: corners).fill(.frame)
            .overlay { Capsule().fill(.onFrame).frame(width: 2.5, height: 22) }
            .frame(width: Self.handle)
            .padding(.vertical, -3)
            .frame(width: Self.reach)
            .contentShape(.accessibility, .rect)
            .accessibilityElement()
            .accessibilityLabel(edge == .start ? "Anfang des Teils" : "Ende des Teils")
            .accessibilityValue(Texts.clock(Double(pick.rate.wholeSeconds(of: edge == .start ? pick.range.lowerBound : pick.range.upperBound))))
            .accessibilityAdjustableAction { direction in
                pick.step(edge, seconds: direction == .increment ? 10 : -10)
                moved(edge)
            }
            .accessibilityIdentifier(edge == .start ? "startHandle" : "endHandle")
    }

    /// One gesture for both, so that the closer one moves, even if the part is only a few points wide.
    private func drag(_ width: CGFloat, _ left: CGFloat, _ right: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { touch in
                if grip == nil {
                    let x = touch.startLocation.x
                    let isStart = abs(x - (left - Self.handle / 2)) < abs(x - (right + Self.handle / 2))
                    grip = isStart ? (.start, x - left) : (.end, x - right)
                }
                guard let grip, abs(grip.offset) < 44 else { return }
                pick.move(grip.edge, to: Int(((touch.location.x - grip.offset) / width * CGFloat(pick.length)).rounded()))
                moved(grip.edge)
            }
            .onEnded { _ in grip = nil }
    }
}
