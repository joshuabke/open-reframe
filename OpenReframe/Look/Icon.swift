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
    /// On the first screen there is a way to the tutorial beside the name.
    var openTutorial: (() -> Void)?

    var body: some View {
        if let openTutorial {
            // Large text needs two lines.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    name
                    Spacer(minLength: 0)
                    help(openTutorial)
                }
                VStack(alignment: .leading, spacing: 0) {
                    name
                    help(openTutorial).padding(.leading, -6)
                }
            }
        } else {
            name
        }
    }

    private func help(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Icon(.iconHelp, size: 19)
                Text("So geht’s").lettering(.help).fixedSize()
            }
            .foregroundStyle(.muted)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
        }
        .buttonStyle(.tap)
        .accessibilityLabel("So geht’s, Tutorial öffnen")
        // The words end where everything else does.
        .padding(.trailing, -6)
    }

    private var name: some View {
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
