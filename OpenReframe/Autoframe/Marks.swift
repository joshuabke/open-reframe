// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The signs of the mockups that look as if drawn with a pen: white with a dark edge, for any picture.
struct PenMark: View {
    enum Kind { case unsure, chosen }

    let kind: Kind
    var size: CGFloat = 26

    var body: some View {
        let stroke = { (width: CGFloat) in StrokeStyle(lineWidth: width * size / 26, lineCap: .round, lineJoin: .round) }
        ZStack {
            Line(kind: kind).stroke(.stage.opacity(0.55), style: stroke(6.5))
            Line(kind: kind).stroke(.frame, style: stroke(3.6))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct Line: Shape {
        let kind: Kind

        func path(in rect: CGRect) -> Path {
            Path { path in
                let point = { (x: Double, y: Double) in CGPoint(x: x, y: y) }
                switch kind {
                case .unsure:
                    path.move(to: point(7.2, 8.2))
                    path.addCurve(to: point(13, 3.2), control1: point(7.6, 4.6), control2: point(10.2, 3))
                    path.addCurve(to: point(17.8, 7.9), control1: point(16.2, 3.4), control2: point(18, 5.4))
                    path.addCurve(to: point(12.8, 15.5), control1: point(17.6, 11.2), control2: point(12.9, 11.6))
                    path.move(to: point(12.6, 21.3))
                    path.addLine(to: point(12.8, 21.6))
                case .chosen:
                    path.move(to: point(5, 13.5))
                    path.addCurve(to: point(9.6, 19.5), control1: point(7, 15.2), control2: point(8.5, 17.1))
                    path.addCurve(to: point(21.5, 3.8), control1: point(12.3, 13.5), control2: point(16, 8))
                }
            }
            .applying(CGAffineTransform(scaleX: rect.width / 26, y: rect.height / 26))
        }
    }
}
