// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// The line at the top of the editor, the overview and the export: the way back, the title and buttons.
struct Header<Heading: View, Buttons: View>: View {
    let icon: ImageResource
    let name: LocalizedStringKey
    let back: () -> Void
    @ViewBuilder let title: Heading
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HeaderLine {
            HeaderButton(icon: icon, name: name, action: back)
            title
                .padding(.leading, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        } buttons: {
            buttons
        }
    }
}

/// As in the bars of the system its text grows only a little; a long press shows a button in large.
struct HeaderLine<Start: View, Buttons: View>: View {
    @ViewBuilder let start: Start
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 0) {
            start
            HStack(spacing: -4) { buttons }.fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 46)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

struct HeaderButton: View {
    let icon: ImageResource
    let name: LocalizedStringKey
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) { Icon(icon).frame(minWidth: 44, minHeight: 44) }
            .buttonStyle(.tap)
            .opacity(isEnabled ? 1 : 0.35)
            .accessibilityLabel(name)
            .accessibilityShowsLargeContentViewer {
                Image(icon)
                Text(name)
            }
    }
}

/// "Export" or "Fertig", at the end of the header.
struct Pill: View {
    let name: LocalizedStringKey
    var isMain = false
    /// It cannot do its work yet. A tap says why, so it is not disabled.
    var isWaiting = false
    let action: () -> Void

    var body: some View {
        let isMain = isMain && !isWaiting
        Button(action: action) {
            Text(name).lettering(.pill).padding(.horizontal, 13).frame(minHeight: 32)
                .foregroundStyle(isMain ? .onStrong : isWaiting ? .muted : .text)
                .background(isMain ? .strong : .raised, in: .capsule)
                .opacity(isWaiting ? 0.75 : 1)
                .frame(minHeight: 44)
                .padding(.leading, 8)
                .padding(.trailing, 6)
        }
        .buttonStyle(.tap)
        .accessibilityHint(isWaiting ? "Geht, sobald alle Schnitte gefunden sind" : "")
    }
}

/// What comes up from the bottom, as high as its content.
struct BottomSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 400

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.top, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.text)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(20)
        .presentationBackground(.panel)
    }
}

/// A line of a sheet that can be tapped, or one with a switch.
struct SheetRow<Icon: View>: View {
    let name: LocalizedStringKey
    var detail: LocalizedStringKey?
    @ViewBuilder let icon: Icon
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        HStack(spacing: 14) {
            icon
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lettering(.sheetRow)
                if let detail { Text(detail).lettering(.small).foregroundStyle(.muted) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .opacity(isEnabled ? 1 : 0.4)
    }
}

/// Between groups of rows.
struct SheetGap: View {
    var body: some View { Color.ground.frame(height: 8) }
}
