// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// All Shots after the search. Until the editor is there they can only be looked at.
struct ShotsScreen: View {
    let project: OpenProject
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shots = project.project.shots
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button(action: close) { Icon(.iconLeft).frame(minWidth: 44, minHeight: 44) }
                    .buttonStyle(.tap)
                    .accessibilityLabel("Zurück")
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(shots.count == 1 ? "1 Shot" : "\(shots.count) Shots").lettering(.header)
                    Text("in \(project.project.targetRatio.description)").lettering(.headerDetail).foregroundStyle(.muted)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 46)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Der Ausschnitt sitzt überall in der Mitte.").lettering(.body)
                    LazyVGrid(columns: Array(repeating: GridItem(spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 14) {
                        ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                            ShotTile(project: project, frames: shot.frames, framing: shot.framing, number: index + 1, showsLength: true)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }
        }
        .foregroundStyle(.text)
        .background(.ground)
        .accessibilityAction(.escape, close)
        .onAppear { project.drawShots() }
    }
}
