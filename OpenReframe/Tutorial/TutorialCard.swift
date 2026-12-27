// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The six cards of the tutorial, in their order.
enum TutorialCard: Int, CaseIterable {
    case clip, editor, autoframe, overview, movement, export

    var title: String? {
        switch self {
        case .clip: nil
        case .editor: "Editor"
        case .autoframe: "Autoframe"
        case .overview: "Shot-Übersicht"
        case .movement: "Bewegung"
        case .export: "Export"
        }
    }

    /// Below the title, as VoiceOver reads it.
    var words: String {
        switch self {
        case .clip: "Open Reframe findet Kamerawechsel automatisch und gruppiert sie. So können sie gemeinsam bearbeitet werden."
        case .editor: "Ein Finger verschiebt den Ausschnitt nur im aktuellen Shot, zwei Finger zoomen."
        case .autoframe: "Setzt in jedem Shot einen festen Ausschnitt auf das, was sich bewegt. Mit dem Knopf rechts am Bild kommen Personen zuerst."
        case .overview: "Du kannst auch mehrere Shots auf einmal ändern und dabei die automatische Gruppierung nutzen und bei Bedarf korrigieren."
        case .movement: "Eckige Klammer auf setzt den Start, eckige Klammer zu das Ende: genau da, wo du gerade bist. Dazwischen wandert der Ausschnitt."
        case .export: "Leg die Oberfläche von TikTok, Instagram, Facebook oder YouTube darüber. Passt alles, tippe auf Export."
        }
    }

    /// The same to look at, with the brackets of the bar as signs.
    func text(_ lettering: Lettering, for size: DynamicTypeSize) -> Text {
        guard self == .movement else { return Text(verbatim: words) }
        var strong = lettering
        strong.weight = 700
        let font = strong.font(for: size)
        let bracket = { (sign: String, end: Framing.End) in Text(verbatim: sign).font(font).foregroundStyle(end.colour) }
        return Text("\(bracket("[", .start)) setzt den Start, \(bracket("]", .end)) das Ende: genau da, wo du gerade bist. Dazwischen wandert der Ausschnitt.")
    }

    /// Of one round, in seconds.
    var duration: Double {
        switch self {
        case .clip: 5
        case .editor, .overview, .export: 8
        case .autoframe: 9
        case .movement: 10
        }
    }

    /// What stands there if nothing is to move: the round when everything has been shown.
    var still: Moment {
        let time = switch self {
        case .clip: 3.0
        case .editor: 3.68
        case .autoframe: 3.5
        case .overview: 6.0
        case .movement: 9.3
        case .export: 7.0
        }
        return Moment(time: time, isStill: true)
    }

    /// In a place of any size. It shows the parts of the app itself wherever there are some.
    @ViewBuilder func drawing(at moment: Moment) -> some View {
        switch self {
        case .clip: ClipDrawing(moment: moment)
        case .editor: EditorDrawing(moment: moment)
        case .autoframe: AutoframeDrawing(moment: moment)
        case .overview: OverviewDrawing(moment: moment)
        case .movement: MovementDrawing(moment: moment)
        case .export: ExportDrawing(moment: moment)
        }
    }
}
