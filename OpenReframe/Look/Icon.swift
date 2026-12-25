// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// An icon of the mockups. It grows with the text and is never read out: the button around it has a name.
struct Icon: View {
    let image: ImageResource
    @ScaledMetric private var size: CGFloat

    init(_ image: ImageResource, size: CGFloat = 22) {
        self.image = image
        _size = ScaledMetric(wrappedValue: size)
    }

    var body: some View {
        Image(image).resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// The wide picture with the part of it that stays, and the name.
struct Brand: View {
    var body: some View {
        HStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 2.5).stroke(.text, lineWidth: 2).frame(width: 28, height: 18).offset(x: 1, y: 1)
                Rectangle().fill(.strong).frame(width: 9, height: 18).offset(x: 15.5, y: 1)
            }
            .frame(width: 30, height: 20, alignment: .topLeading)
            .accessibilityHidden(true)
            Text(verbatim: "Open Reframe").lettering(.brand)
        }
        .frame(minHeight: 44)
    }
}
