// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "Schnitt korrigieren": split a Shot at one exact frame, or join it with a neighbour.
struct CutSheet: View {
    let editing: Editing
    @State private var cut: Int
    @State private var pictures: CutPictures
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(editing: Editing) {
        self.editing = editing
        // The new Shot begins with the frame that is seen, and the old one keeps at least one.
        let places = Self.places(editing)
        _cut = State(initialValue: max(editing.shot.start + 1, min(editing.player.frame, places.upperBound - 1)))
        _pictures = State(initialValue: CutPictures(editing.player))
    }

    /// Where a new Shot can begin: only where there are pictures.
    private static func places(_ editing: Editing) -> Range<Int> { editing.shot.frames.clamped(to: editing.there).dropFirst() }

    var body: some View {
        let (index, count) = (editing.index, editing.project.project.shots.count)
        let places = Self.places(editing)
        BottomSheet {
            Text("Schnitt korrigieren").lettering(.sheetTitle).padding(.horizontal, 20).accessibilityAddTraits(.isHeader)
            Group {
                if places.isEmpty {
                    Text("Shot \(index + 1) ist nur ein Bild lang und lässt sich nicht teilen.")
                } else {
                    Text("Geteilt wird dort, wo das Video gerade steht. Hier stellst du es aufs Bild genau ein.")
                }
            }
            .lettering(.sheetText).foregroundStyle(.muted).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
            if !places.isEmpty { split(places, index) }
            SheetGap().padding(.top, 8)
            Group {
                Button { finish(editing.joinWithNext) } label: { SheetRow(name: "Mit nächstem Shot verbinden") { Icon(.iconJoin) } }
                    .disabled(index + 1 >= count)
                    .padding(.horizontal, 20)
                Divider().overlay(.line)
                Button { finish(editing.joinWithPrevious) } label: {
                    SheetRow(name: "Mit vorherigem Shot verbinden") { Icon(.iconJoin).scaleEffect(x: -1) }
                }
                .disabled(index == 0)
                .padding(.horizontal, 20)
            }
            .buttonStyle(.tap)
        }
        .onChange(of: cut, initial: true) { pictures.show(cut) }
        // The search has found a Cut in this Shot, or its end.
        .onChange(of: places) { if !places.isEmpty { cut = min(max(cut, places.lowerBound), places.upperBound - 1) } }
    }

    @ViewBuilder private func split(_ places: Range<Int>, _ index: Int) -> some View {
        HStack(alignment: .top, spacing: 4) {
            side(pictures.before, UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 6), "Shot \(index + 1) endet hier", .small).foregroundStyle(.muted)
            side(pictures.after, UnevenRoundedRectangle(bottomTrailingRadius: 6, topTrailingRadius: 6), "Neuer Shot ab hier", .chosen)
        }
        .padding(.horizontal, 16).padding(.top, 2)
        slider(places).padding(.horizontal, 32)
        HStack(spacing: 8) {
            Button { cut -= 1 } label: {
                Icon(.iconLeft)
                Text("1 Bild")
            }
            .disabled(cut <= places.lowerBound)
            .accessibilityLabel("Ein Bild früher")
            Button { cut += 1 } label: {
                Text("1 Bild")
                Icon(.iconRight)
            }
            .disabled(cut >= places.upperBound - 1)
            .accessibilityLabel("Ein Bild später")
        }
        .buttonStyle(.wide(.plain))
        .buttonRepeatBehavior(.enabled)
        .padding(.horizontal, 16)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button("Abbrechen") { dismiss() }.buttonStyle(.wide(.quiet))
            Button("Hier teilen") { finish { editing.split(at: cut) } }.buttonStyle(.wide(.main))
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
    }

    private func side(_ picture: CGImage?, _ shape: UnevenRoundedRectangle, _ name: LocalizedStringKey, _ lettering: Lettering) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.raised
                .overlay { if let picture { Image(decorative: picture, scale: 1).resizable().scaledToFit() } }
                // A tall Source would take the whole screen.
                .aspectRatio(max(editing.project.project.source.aspectRatio, 1), contentMode: .fit)
                .clipShape(shape)
            Text(name).lettering(lettering)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func slider(_ places: Range<Int>) -> some View {
        let share = places.count > 1 ? Double(cut - places.lowerBound) / Double(places.count - 1) : 0
        return GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.raised).frame(height: 4)
                Capsule().fill(.text).frame(width: share * space.size.width, height: 4)
                Circle().fill(.text).frame(width: 28, height: 28).shadow(color: .stage.opacity(0.45), radius: 2.5, y: 1).offset(x: share * space.size.width - 14)
            }
            .frame(maxHeight: .infinity)
            .contentShape(.rect.inset(by: -14))
            .gesture(DragGesture(minimumDistance: 0).onChanged { touch in
                let share = min(max(touch.location.x / space.size.width, 0), 1)
                cut = places.lowerBound + Int((share * Double(places.count - 1)).rounded())
            })
        }
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Schnitt")
        .accessibilityValue("Bild \(cut - places.lowerBound + 1) von \(places.count)")
        .accessibilityAdjustableAction { cut = min(max(cut + ($0 == .increment ? 1 : -1), places.lowerBound), places.upperBound - 1) }
        .accessibilityIdentifier("cut")
    }

    private func finish(_ change: () -> Void) {
        dismiss()
        change()
    }
}

/// The last picture before a Cut and the first one after it. A finger is faster than the decoder: while it works, only the
/// last wish is kept.
@MainActor @Observable
private final class CutPictures {
    private(set) var before: CGImage?
    private(set) var after: CGImage?
    private let player: PreviewPlayer
    private var wanted: Int?
    private var isBusy = false

    init(_ player: PreviewPlayer) { self.player = player }

    func show(_ cut: Int) {
        wanted = cut
        guard !isBusy else { return }
        isBusy = true
        Task {
            while let cut = wanted {
                wanted = nil
                let film = player.film
                async let before = film.still(at: cut - 1, longSide: 600)
                async let after = film.still(at: cut, longSide: 600)
                (self.before, self.after) = (try? await before, try? await after)
            }
            isBusy = false
        }
    }
}
