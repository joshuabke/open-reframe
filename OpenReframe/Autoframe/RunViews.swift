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
        HStack(spacing: 4) {
            RunProgress(project: project, run: run, isInEditor: true)
            Button(action: project.autoframing.cancel) {
                Text("Abbrechen").underline(true, color: .overPicture.opacity(0.5)).padding(.horizontal, 8).frame(minHeight: 44)
            }
            .buttonStyle(.tap)
            .accessibilityLabel("Autoframe abbrechen")
        }
        .lettering(.message)
        .padding(.leading, 12).padding(.trailing, 4)
        .foregroundStyle(.overPicture)
        .background(.message, in: .rect(cornerRadius: 10))
        .padding(.horizontal, 14)
    }
}

/// The first words of the overview: where the Crops are, and what Autoframe made of them.
struct OverviewWords: View {
    let project: OpenProject
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let (shots, autoframing) = (project.project.shots, project.autoframing)
        let unsure = shots.count(where: \.isUnsure)
        VStack(alignment: .leading, spacing: 0) {
            words(shots, unsure, autoframing.note)
                .lettering(.body)
                .accessibilityLabel(words(shots, unsure, autoframing.note, isSpoken: true))
            if unsure > 0 {
                Button { autoframing.showsOnlyUnsure.toggle() } label: {
                    Text(autoframing.showsOnlyUnsure ? "Alle Shots zeigen" : unsure == 1 ? "Den unsicheren ansehen" : "Die \(unsure) unsicheren ansehen")
                        .underline(true, color: .muted).lettering(.heading).frame(minHeight: 44)
                }
                .buttonStyle(.tap)
                .padding(.top, -6)
                .padding(.bottom, -8)
            }
        }
        .onChange(of: unsure, initial: true) { if unsure == 0 { autoframing.showsOnlyUnsure = false } }
    }

    /// - Parameter isSpoken: for VoiceOver, which does not see the "?" on the Shots.
    private func words(_ shots: ShotList, _ unsure: Int, _ note: Autoframing.Note?, isSpoken: Bool = false) -> Text {
        if let words = note?.words { return Text(verbatim: words) }
        let set = shots.count { $0.mode == .autoframe }
        var none = 0
        if case .found(let withoutSubject, _)? = note { none = shots.countWithoutSubject(withoutSubject) }
        guard set > 0 else {
            if none > 0 { return Text(verbatim: Texts.autoframe(set: 0, unsure: 0, withoutSubject: none)) }
            return shots.contains(where: \.isChangedByHand) || !shots.allSatisfy { $0.framing == .centred }
                ? Text("Tippe auf einen Shot, wenn der Ausschnitt dort woanders hin soll.")
                : Text("Der Ausschnitt sitzt überall in der Mitte. Tippe auf einen Shot, wenn er dort woanders hin soll.")
        }
        var words = set == shots.count ? Text("Autoframe hat den Ausschnitt gesetzt.") : Text("Autoframe hat den Ausschnitt in \(set) von \(shots.count) Shots gesetzt.")
        if unsure > 0 {
            words = words + (isSpoken
                ? Text(verbatim: " Bei \(Texts.shots(unsure)) war es unsicher.")
                : Text(" Bei \(Text("?").font(Lettering.heading.font(for: typeSize))) war es unsicher."))
        }
        if none > 0 { words = words + Text(verbatim: " " + Texts.withoutSubject(none)) }
        return words
    }
}
