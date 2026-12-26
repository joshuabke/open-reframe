// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation
import ReframeCore

/// Why something did not work, in words for the user. The details are in the log.
struct Problem: Equatable {
    var title: String
    var reason: String
    var help: String
    var remedy: Remedy

    enum Remedy: Equatable {
        /// Only another video helps.
        case otherVideo
        /// The same again may work now.
        case again
    }

    private static let full = "Dein iPhone ist voll"

    /// The Proxy cannot be played.
    static let preview = Problem(
        title: "Die Vorschau lässt sich nicht öffnen",
        reason: "Die kleine Kopie, die Open Reframe zum Bearbeiten angelegt hat, ist unvollständig.",
        help: "Versuch es noch einmal, dann wird sie neu gemacht. Deine Ausschnitte bleiben, wie sie sind.", remedy: .again
    )

    private init(title: String, reason: String, help: String, remedy: Remedy) {
        (self.title, self.reason, self.help, self.remedy) = (title, reason, help, remedy)
    }

    /// While a video is loaded and copied.
    init(loading name: String?, _ error: any Error) {
        let quoted = name.map { "„\($0)“" }
        switch error {
        case SourceError.noPictures:
            title = "In dieser Datei ist kein Video"
            reason = "\(quoted ?? "Die Datei") enthält keine Bilder."
            help = "Such ein anderes Video aus."
            remedy = .otherVideo
        case SourceError.changedSpeed:
            title = "Dieses Video wechselt das Tempo"
            reason = "\(quoted ?? "Es") hat Stellen, die erst beim Abspielen schneller oder langsamer werden."
            help = "Exportiere es im Schnittprogramm als neues Video. Dann klappt es."
            remedy = .otherVideo
        case _ where error.isInterruption:
            title = "Das Video ließ sich nicht prüfen"
            reason = "Dein iPhone konnte \(quoted ?? "es") gerade nicht öffnen."
            help = "Versuch es noch einmal."
            remedy = .again
        case _ where error.isUnreadableFile:
            title = "Dieses Video kann dein iPhone nicht lesen"
            reason = "\(quoted ?? "Es") ist in einem Format gespeichert, das iOS nicht öffnen kann."
            help = "Exportiere es im Schnittprogramm als H.264 oder HEVC. Dann klappt es."
            remedy = .otherVideo
        case is SourceError:
            title = "Das Video ließ sich nicht prüfen"
            reason = "Dein iPhone konnte \(quoted ?? "es") nicht öffnen."
            help = "Versuch es noch einmal. Bleibt es dabei, exportiere es im Schnittprogramm als H.264 oder HEVC."
            remedy = .again
        case LibraryError.diskFull(let needed?):
            (title, reason) = (Self.full, "Für dieses Video müssen \(Texts.size(needed)) frei sein.")
            help = "Lösch etwas, das du nicht mehr brauchst, und versuch es noch einmal."
            remedy = .again
        case LibraryError.diskFull,
             _ where error.isPhoneFull:
            (title, reason) = (Self.full, "Für dieses Video reicht der Platz nicht.")
            help = "Lösch etwas, das du nicht mehr brauchst, und versuch es noch einmal."
            remedy = .again
        case _ where error.isConnectionMissing:
            title = "Keine Verbindung"
            reason = "Das Video liegt noch in iCloud, und dein iPhone kann es gerade nicht holen."
            help = "Versuch es noch einmal, sobald du wieder im Internet bist."
            remedy = .again
        default:
            title = "Das Video ließ sich nicht laden"
            reason = "Liegt es noch in iCloud, braucht dein iPhone dafür eine Verbindung zum Internet."
            help = "Versuch es noch einmal."
            remedy = .again
        }
    }

    /// While the finished film is made. Nothing happened to the Shots.
    init(exporting error: any Error) {
        remedy = .again
        switch error {
        case ExportError.notEnoughSpace(let needed, _):
            (title, reason) = (Self.full, "Für den Export müssen \(Texts.size(Int64(needed))) frei sein.")
            help = "Lösch etwas, das du nicht mehr brauchst, und versuch es noch einmal. Deine Ausschnitte sind gespeichert."
        case ExportError.diskFull,
             _ where error.isPhoneFull:
            (title, reason) = (Self.full, "Für den Export reicht der Platz nicht.")
            help = "Lösch etwas, das du nicht mehr brauchst, und versuch es noch einmal. Deine Ausschnitte sind gespeichert."
        case ExportError.notEncodable(_, let width, let height):
            title = "Diese Größe schafft dein iPhone nicht"
            reason = "Es kann kein Video mit \(Texts.pixels(width, height)) Pixeln in diesem Format schreiben."
            help = "Nimm „Social“ oder die andere Datei."
        case ExportError.unreadableSound:
            title = "Der Ton lässt sich nicht lesen"
            reason = "Dein iPhone konnte den Ton dieses Videos nicht übernehmen."
            help = "Versuch es noch einmal. Bleibt es dabei, exportiere das Original im Schnittprogramm mit AAC-Ton."
        default:
            title = "Der Export hat nicht geklappt"
            reason = "Dein iPhone ist an einer Stelle des Videos nicht weitergekommen."
            help = "Versuch es noch einmal. Deine Ausschnitte sind gespeichert."
        }
    }

    /// While the Cuts of a Project are searched.
    init(searching name: String, _ error: any Error) {
        remedy = .again
        if case ProxyError.diskFull = error {
            title = Self.full
            reason = "Zum Bearbeiten legt Open Reframe eine kleine Kopie deines Videos an. Dafür reicht der Platz nicht."
            help = "Lösch etwas, das du nicht mehr brauchst. Dann geht es an derselben Stelle weiter."
        } else {
            title = "Die Schnittsuche ist stehen geblieben"
            if error.isHang || error.isInterruption {
                reason = "Beim Lesen von „\(name)“ ging es nicht weiter."
                help = "Versuch es noch einmal."
            } else {
                reason = "„\(name)“ lässt sich an einer Stelle nicht weiter lesen."
                help = "Versuch es noch einmal. Bleibt es dabei, ist die Datei wahrscheinlich beschädigt."
            }
        }
    }
}
