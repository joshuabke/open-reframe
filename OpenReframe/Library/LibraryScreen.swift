// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The first screen: what the app does, or the videos that are there already, and a new one.
struct LibraryScreen: View {
    let model: AppModel
    let pickPhoto: () -> Void
    let pickFile: () -> Void
    let openTutorial: () -> Void

    var body: some View {
        if let entries = model.entries {
            if entries.isEmpty {
                Page(brand: Brand(openTutorial: openTutorial)) { _ in
                    Title("Lade ein Video")
                    Text("Open Reframe findet jeden Kamerawechsel und gruppiert Shots automatisch.")
                        .lettering(.body).foregroundStyle(.muted)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Zielformat").lettering(.heading).accessibilityAddTraits(.isHeader)
                        ratios
                    }
                } bottom: {
                    pickers
                    Note("Dein Video bleibt auf dem Handy. Es wird nichts hochgeladen.")
                }
            } else {
                VideoList(
                    entries: entries, open: { entry in Task { await model.open(entry) } }, delete: { entry in Task { await model.delete(entry) } },
                    openTutorial: openTutorial
                ) {
                    Text("Neues Video").lettering(.heading).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                    ratios
                    pickers
                    Note("Zum Löschen ein Video nach links wischen. In Fotos und Dateien bleibt das Original erhalten.")
                }
            }
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var ratios: some View { RatioPicker(ratio: Bindable(model).targetRatio) }

    @ViewBuilder private var pickers: some View {
        Button(action: pickPhoto) {
            Icon(.iconPhoto)
            Text("Aus Fotos wählen")
        }
        .buttonStyle(.wide(.main))
        Button(action: pickFile) {
            Icon(.iconFolder)
            Text("Aus Dateien wählen")
        }
        .buttonStyle(.wide(.plain))
    }
}

/// "Deine Videos". A list of the system, because of its swipe to delete.
private struct VideoList<Bottom: View>: View {
    let entries: [Library.Entry]
    let open: (Library.Entry) -> Void
    let delete: (Library.Entry) -> Void
    let openTutorial: () -> Void
    @ViewBuilder let bottom: Bottom
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            // Stays in reach, however many videos there are.
            if !typeSize.isAccessibilitySize { brand.padding(.horizontal, Look.margin) }
            List {
                Group {
                    // Very large text would leave no room for the list, so there everything scrolls.
                    if typeSize.isAccessibilitySize { brand }
                    Title("Deine Videos").padding(EdgeInsets(top: 18, leading: 0, bottom: 13, trailing: 0))
                    ForEach(entries) { entry in
                        VideoCard(entry: entry, open: { open(entry) })
                            .padding(.vertical, 5)
                            .swipeActions(allowsFullSwipe: false) {
                                Button("Löschen", role: .destructive) { delete(entry) }
                            }
                    }
                    if typeSize.isAccessibilitySize { buttons.padding(.top, 13) }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: Look.margin, bottom: 0, trailing: Look.margin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            if !typeSize.isAccessibilitySize { buttons.padding(.horizontal, Look.margin).padding(.top, 10) }
        }
        .foregroundStyle(.text)
        .background(.ground)
    }

    private var brand: some View {
        Brand(openTutorial: openTutorial).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
    }

    private var buttons: some View {
        VStack(spacing: 8) { bottom }.padding(.bottom, 16)
    }
}

private struct VideoCard: View {
    let entry: Library.Entry
    let open: () -> Void

    var body: some View {
        switch entry.content {
        case .project(let project):
            Button(action: open) { card(name: project.name, Self.state(of: project, isExported: entry.hasExport), isOpenable: true) }
                .buttonStyle(.tap)
                .accessibilityIdentifier("video")
        case .unreadable(let name, let isNewer):
            card(
                name: name ?? "Unbekanntes Video",
                isNewer ? "Mit einer neueren Version von Open Reframe gespeichert" : "Lässt sich nicht öffnen", isOpenable: false
            )
        }
    }

    private static func state(of project: Project, isExported: Bool) -> String {
        let ratio = project.targetRatio.description
        switch project.state {
        case .waitingForRange: return "\(ratio), Teil noch nicht gewählt"
        case .searchingForCuts: return "\(ratio), Schnittsuche noch nicht fertig"
        case .failed: return "\(ratio), Schnittsuche stehen geblieben"
        case .ready:
            let changed = project.shots.count(where: \.isChangedByHand)
            let shots = project.shots.count == 1 ? "1 Shot" : "\(project.shots.count) Shots"
            return "\(ratio), \(shots)" + (isExported ? ", exportiert" : changed > 0 ? ", \(changed) geändert" : "")
        }
    }

    /// It may come after the card. Then the folder has grown.
    private var picture: some View {
        StoredPicture(file: ShotPictures(folder: entry.folder.thumbs).cover, version: Int(entry.bytes), longSide: 480, fills: true)
    }

    private func card(name: String, _ state: String, isOpenable: Bool) -> some View {
        HStack(spacing: 14) {
            Color.raised
                .overlay { picture }
                .frame(width: 52, height: 92)
                .clipShape(.rect(cornerRadius: 4))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name).lettering(.heading).lineLimit(3).truncationMode(.middle)
                Group {
                    Text(verbatim: state)
                    Text(verbatim: "\(Texts.day(entry.lastChange)), \(Texts.size(entry.bytes))")
                }
                .lettering(.small)
                .foregroundStyle(.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isOpenable { Icon(.iconRight) }
        }
        .padding(12)
        .background(.panel, in: .rect(cornerRadius: Look.radius))
        .accessibilityElement(children: .combine)
    }
}
