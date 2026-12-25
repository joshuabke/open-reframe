// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The target ratio of the next video: four common ones and any other.
struct RatioPicker: View {
    @Binding var ratio: TargetRatio
    @State private var isAskingForOwn = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let isOwn = !TargetRatio.presets.contains(ratio)
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 5), spacing: 8) {
            ForEach(TargetRatio.presets, id: \.self) { preset in
                choice(preset.description, isChosen: ratio == preset) {
                    let size = Self.size(of: preset)
                    RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 2).frame(width: size.width, height: size.height)
                } action: {
                    ratio = preset
                }
            }
            choice(isOwn ? ratio.description : "Frei", isChosen: isOwn) { Icon(.iconSliders) } action: { isAskingForOwn = true }
                .accessibilityLabel(isOwn ? "Eigenes Format, \(ratio.description)" : "Frei")
        }
        .sheet(isPresented: $isAskingForOwn) { OwnRatioSheet(ratio: $ratio) }
    }

    /// As drawn in the mockups: about equally large, not equally high.
    private static func size(of ratio: TargetRatio) -> CGSize {
        switch ratio.description {
        case "9:16": CGSize(width: 27, height: 48)
        case "4:5": CGSize(width: 35, height: 44)
        case "1:1": CGSize(width: 38, height: 38)
        default: CGSize(width: 46, height: 26)
        }
    }

    private func choice(_ name: String, isChosen: Bool, @ViewBuilder shape: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                shape()
                Text(verbatim: name).lettering(isChosen ? .chosen : .choice).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.bottom, 10)
            .padding(.top, 5)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .bottom)
            .foregroundStyle(isChosen ? .text : .muted)
            .background(.panel, in: .rect(cornerRadius: Look.radius))
            .overlay { if isChosen { RoundedRectangle(cornerRadius: Look.radius).strokeBorder(.strong, lineWidth: 2) } }
        }
        .buttonStyle(.tap)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Any other target ratio, as two numbers.
private struct OwnRatioSheet: View {
    @Binding var ratio: TargetRatio
    @State private var width = ""
    @State private var height = ""
    @FocusState private var isWidthFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var own: TargetRatio? { Int(width).flatMap { width in Int(height).flatMap { TargetRatio(width, $0) } } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Eigenes Format").lettering(.brand).accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    field("Breite", $width).focused($isWidthFocused)
                    Text(verbatim: ":").lettering(.fieldValue).accessibilityHidden(true)
                    field("Höhe", $height)
                }
                Note("Zwei ganze Zahlen von \(TargetRatio.sides.lowerBound) bis \(TargetRatio.sides.upperBound), zum Beispiel 21 : 9.")
                Button("Übernehmen") {
                    if let own { ratio = own }
                    dismiss()
                }
                .buttonStyle(.wide(.main))
                .disabled(own == nil)
                .opacity(own == nil ? 0.4 : 1)
            }
            .padding(Look.margin)
            .padding(.top, 10)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(.text)
        .presentationDetents([.height(290), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ground)
        .onAppear { isWidthFocused = true }
    }

    private func field(_ name: LocalizedStringKey, _ value: Binding<String>) -> some View {
        VStack(spacing: 0) {
            Text(name).lettering(.fieldName).foregroundStyle(.muted).accessibilityHidden(true)
            TextField(name, text: value, prompt: Text(verbatim: "")).lettering(.fieldValue).keyboardType(.numberPad).multilineTextAlignment(.center)
                .accessibilityLabel(Text(name))
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .background(.panel, in: .rect(cornerRadius: Look.radius))
    }
}
