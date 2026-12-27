// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// A page outside of the editor: name of the app, content, and buttons at the bottom that stay in reach while the
/// content scrolls. With very large text they would take the whole screen, so there they scroll with the rest.
struct Page<Content: View, Bottom: View>: View {
    var spacing: CGFloat = 18
    var brand = Brand()
    /// Gets the height of the page.
    @ViewBuilder let content: (CGFloat) -> Content
    @ViewBuilder let bottom: Bottom
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { space in
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: spacing) {
                        top(space.size.height)
                        Spacer(minLength: 0)
                        buttons
                    }
                    .frame(minHeight: space.size.height)
                }
            } else {
                VStack(spacing: 0) {
                    ScrollView { top(space.size.height).padding(.bottom, spacing) }
                    buttons
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.ground)
        .foregroundStyle(.text)
    }

    private func top(_ height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            brand
            content(height)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Look.margin)
        .padding(.top, 6)
    }

    private var buttons: some View {
        VStack(spacing: 8) { bottom }
            .padding(.horizontal, Look.margin)
            .padding(.bottom, 16)
    }
}

struct Title: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text).lettering(.title).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// The small centred text above the buttons.
struct Note: View {
    let text: LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Balanced(isOn: !typeSize.isAccessibilitySize) {
            Text(text).lettering(.small).foregroundStyle(.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Lines of about the same length, like `text-wrap: balance`: as narrow as it gets without another line.
private struct Balanced: Layout {
    let isOn: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        var size = text.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        var tooNarrow = size.width / 2
        while isOn, size.width - tooNarrow > 2 {
            let width = (size.width + tooNarrow) / 2
            if text.sizeThatFits(ProposedViewSize(width: width, height: nil)).height > size.height { tooNarrow = width } else { size.width = width }
        }
        return size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// How far something is: the number, the bar, and a line with details.
struct ProgressBlock: View {
    /// Nil if the system does not say how far it is.
    let fraction: Double?
    let left: LocalizedStringKey
    var right: LocalizedStringKey = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let fraction {
                Text(Texts.percent(fraction)).lettering(.percent).lineLimit(1).minimumScaleFactor(0.5)
            }
            ProgressBar(fraction: fraction)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Text(left)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text(right)
            }
            .lettering(.value)
            .foregroundStyle(.muted)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("progress")
    }
}

struct ProgressBar: View {
    /// Nil if the system does not say how far it is.
    let fraction: Double?
    var height: CGFloat = 10
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.raised)
                if let fraction {
                    Rectangle().fill(.strong).frame(width: space.size.width * min(max(fraction, 0), 1))
                } else {
                    // A quarter of the bar that goes back and forth.
                    let part = space.size.width / 4
                    Capsule().fill(.strong).frame(width: part)
                        .phaseAnimator(reduceMotion ? [0.5] : [0, 1]) { bar, phase in
                            bar.offset(x: phase * (space.size.width - part))
                        } animation: { _ in .easeInOut(duration: 1.2) }
                }
            }
            .clipShape(.capsule)
        }
        .frame(height: height)
    }
}
