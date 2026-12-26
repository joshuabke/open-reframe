// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import SwiftUI

/// "Shot 4 von 11", or "von 11+" as long as more may be found. Where that is too wide, only the Shot is seen, but VoiceOver
/// reads all of it.
struct ShotTitle: View {
    let project: OpenProject
    let number: Int

    var body: some View {
        let (count, isUnfinished) = (project.project.shots.count, project.isUnfinished)
        let name = Text("Shot \(number)").lettering(.header)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                name
                (isUnfinished ? Text("von \(count)+") : Text("von \(count)")).lettering(.headerDetail).foregroundStyle(.muted)
            }
            name
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isUnfinished ? "Shot \(number) von bisher \(count)" : "Shot \(number) von \(count)")
    }
}

/// In the editor, on top of the picture: the video has caught up with the search.
struct WaitingWords: View {
    let project: OpenProject

    var body: some View {
        Ring(share: project.shareSearched, size: 18, track: .overPicture.opacity(0.3))
        Text("Wird noch gesucht, gleich geht es weiter")
            .onAppear { AccessibilityNotification.Announcement("Wird noch gesucht, gleich geht es weiter").post() }
    }
}

/// In the editor: the search has stopped, and what it has found can still be edited.
struct SearchProblemMessage: View {
    let project: OpenProject
    let problem: Problem

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: problem.title)
            Button(action: project.tryAgain) {
                Text("Weitersuchen").underline(true, color: .overPicture.opacity(0.5)).padding(.horizontal, 8).frame(minHeight: 44)
            }
            .buttonStyle(.tap)
        }
        .lettering(.message)
        .padding(.leading, 12).padding(.trailing, 4).padding(.vertical, 3)
        .foregroundStyle(.overPicture)
        .background(.message, in: .rect(cornerRadius: 10))
        .padding(.horizontal, 14)
    }
}

/// The first words of the overview as long as not all Shots are found.
struct SearchWords: View {
    let project: OpenProject

    var body: some View {
        if let problem = project.searchProblem {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: problem.title).lettering(.heading)
                Text(verbatim: "\(problem.reason) \(problem.help) Die Shots bis hierher kannst du schon bearbeiten.").lettering(.small).foregroundStyle(.muted)
                Button("Weitersuchen", action: project.tryAgain).buttonStyle(.wide(.plain))
            }
        } else {
            Text("Die App sucht noch nach Schnitten, neue Shots kommen hinten dazu. Du kannst schon anfangen.").lettering(.body)
        }
    }
}
