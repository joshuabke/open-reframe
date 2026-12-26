// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import OSLog
import ReframeCore
import SwiftUI

/// "Auf ähnliche Shots anwenden": the Shots that look like this one, to pick from.
struct SimilarSheet: View {
    let editing: Editing
    /// First frame of the Shot whose Crop the others get.
    @State private var start: Int
    @State private var all: [SimilarShot]?
    @State private var isBroken = false
    /// Those the user has tapped, so they are the opposite of what was offered.
    @State private var tapped: Set<Range<Int>> = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(editing: Editing) {
        self.editing = editing
        _start = State(initialValue: editing.shot.start)
    }

    /// That Shot. The editor may look at another one meanwhile: at the next, if a Cut is found in front of its picture.
    private var index: Int { editing.shots.index(at: start) ?? editing.index }

    /// Without those in which a Cut was found meanwhile.
    private var found: [SimilarShot]? { all?.filter { editing.shots.index(of: $0.shot) != nil } }

    var body: some View {
        let project = editing.project
        BottomSheet {
            Text("Auf ähnliche Shots anwenden").lettering(.sheetTitle).padding(.horizontal, 20).accessibilityAddTraits(.isHeader)
            Group {
                if let found {
                    Text(found.isEmpty
                        ? "Keiner sieht aus wie Shot \(index + 1)."
                        : "Diese Shots sehen aus wie Shot \(index + 1). Tippe an, welche denselben Ausschnitt bekommen.")
                } else if isBroken {
                    Text("Das hat nicht geklappt. Schließ das Blatt und versuch es noch einmal.")
                } else {
                    Text("Ähnliche Shots werden gesucht: \(project.looks.done) von \(project.looks.count) angesehen")
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .lettering(.sheetText).foregroundStyle(.muted).padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
            if let found, !found.isEmpty { tiles(found) }
            buttons
        }
        .task(id: project.returns) {
            guard all == nil else { return }
            isBroken = false
            do { all = try await project.looks.similar(to: start) } catch {
                guard !Task.isCancelled else { return }
                Logger.app.error("similar: \(error.logText, privacy: .public)")
                isBroken = true
            }
        }
    }

    private func isChosen(_ similar: SimilarShot) -> Bool { similar.isSelected != tapped.contains(similar.shot) }

    private func tiles(_ found: [SimilarShot]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(found, id: \.shot) { similar in
                    let isChosen = isChosen(similar)
                    Button { tapped.formSymmetricDifference([similar.shot]) } label: { tile(similar, isChosen) }
                        .buttonStyle(.tap)
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20).padding(.top, 5).padding(.bottom, 6)
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What it looks like afterwards.
    @ViewBuilder private func tile(_ similar: SimilarShot, _ isChosen: Bool) -> some View {
        let project = editing.project, shots = project.project.shots
        if let index = shots.index(of: similar.shot) {
            let length = Texts.length(project.project.timeline.rate.seconds(of: similar.shot.count))
            VStack(alignment: .leading, spacing: 8) {
                ShotPicture(project: project, frames: similar.shot, framing: shots[isChosen ? self.index : index].framing)
                    .overlay(alignment: .topTrailing) { if isChosen { PenMark(kind: .chosen).padding(2) } }
                    .overlay { if isChosen { RoundedRectangle(cornerRadius: 7).inset(by: -3.25).stroke(.strong, lineWidth: 2.5) } }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(verbatim: "\(index + 1)").lettering(.shotNumber)
                    Spacer(minLength: 0)
                    Text(verbatim: shots[index].isChangedByHand ? "von Hand gesetzt" : length).lettering(.shotLength).foregroundStyle(.muted)
                        .multilineTextAlignment(.trailing)
                }
            }
            .frame(width: 92)
            .opacity(isChosen ? 1 : 0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Shot \(index + 1)")
            .accessibilityValue(shots[index].isChangedByHand ? "von Hand gesetzt" : length)
        }
    }

    private var buttons: some View {
        let chosen = (found ?? []).filter(isChosen).map(\.shot)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button("Abbrechen") { dismiss() }.buttonStyle(.wide(.plain)).fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
            if found?.isEmpty != true {
                Button("Auf \(Texts.shots(chosen.count)) anwenden") {
                    dismiss()
                    editing.apply(from: start, to: chosen)
                }
                .buttonStyle(.wide(.main))
                .disabled(chosen.isEmpty)
                .opacity(chosen.isEmpty ? 0.4 : 1)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                .minimumScaleFactor(0.8)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
    }
}
