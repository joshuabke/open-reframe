// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// "Shot 3 von 12". Alone in its view, because it changes with every Shot, and there may be hundreds.
private struct RunProgress: View {
    let project: OpenProject
    let run: Autoframing.Run
    /// Beside the button that was tapped. Elsewhere it needs the number of the Shot.
    var isInEditor = false

    var body: some View {
        Group {
            if run.isSwitch, isInEditor {
                Text(run.attention == .people ? "Sucht nach Personen" : "Sucht nach Bewegung")
            } else if case .shot(let frames) = run.wish {
                Text("Autoframe sucht in Shot \((project.project.shots.index(at: frames.lowerBound) ?? 0) + 1)")
            } else {
                Text("Autoframe: Shot \(min(project.autoframing.done + 1, run.count)) von \(run.count)")
            }
        }
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("autoframe-progress")
    }
}

/// In the overview, above what can be done meanwhile.
struct RunPanel: View {
    let project: OpenProject
    let run: Autoframing.Run

    var body: some View {
        HStack(spacing: 8) {
            RunProgress(project: project, run: run).lettering(.choice)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .overlay(alignment: .bottom) { Bar(autoframing: project.autoframing, run: run) }
            Button(action: project.autoframing.cancel) {
                Text("Abbrechen").lettering(.chosen).padding(.horizontal, 12).frame(minHeight: 44)
            }
            .buttonStyle(.tap)
            .accessibilityLabel("Autoframe abbrechen")
        }
        .padding(EdgeInsets(top: 4, leading: 12, bottom: 10, trailing: 0))
        .background(.panel, in: .rect(cornerRadius: Look.radius))
    }

    private struct Bar: View {
        let autoframing: Autoframing
        let run: Autoframing.Run

        var body: some View {
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Capsule().fill(.raised)
                    Capsule().fill(.strong).frame(width: space.size.width * Double(autoframing.done) / Double(run.count))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
        }
    }
}

/// In the editor, on top of the picture.
struct RunMessage: View {
    let project: OpenProject
    let run: Autoframing.Run

    var body: some View {
        ActionMessage(name: "Abbrechen", spokenName: "Autoframe abbrechen", action: project.autoframing.cancel) {
            RunProgress(project: project, run: run, isInEditor: true)
        }
    }
}
