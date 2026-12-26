// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// The Modes in the editor.
extension Editing {
    var mode: Mode { shot.mode }

    /// Autoframe is looking at this Shot.
    private var isBeingFramed: Bool { project.autoframing.run?.wish == wish || isMovementSearched }

    /// The Shot has just been switched to Movement, and a better one is looked for.
    var isMovementSearched: Bool { project.autoframing.movementSearch == shot.frames }

    /// Autoframe cannot look yet, and there is no suggestion from before.
    var isWaitingForCuts: Bool { project.autoframing.waits(for: wish) && !shot.hasSuggestion }

    private var wish: Autoframing.Wish { .shot(shot.frames) }

    func choose(_ mode: Mode) {
        // Who chooses another Mode does not want the suggestion any more.
        if mode != .autoframe, mode != self.mode, isBeingFramed { project.autoframing.cancel() }
        switch mode {
        case .autoframe where shot.hasSuggestion: change { [index] in $0.withMode(.autoframe, at: index) }
        case .autoframe: project.autoframing.start(wish)
        case .movement: chooseMovement()
        case .manual: change { [index] in $0.withMode(.manual, at: index) }
        }
    }

    /// Looks again, also if there is a suggestion or the user has changed the Shot.
    func suggestAgain() { project.autoframing.start(wish) }

    /// What Autoframe looks at in this Shot. While it searches for something else, already that.
    var attention: Attention { project.autoframing.attention(in: shot) }

    /// - Parameter start: the first frame of the Shot whose Crop the others get.
    func apply(from start: Int, to others: [Range<Int>]) {
        change { shots in shots.index(at: start).map { shots.like($0, for: others) } ?? shots }
        say("Auf \(Texts.shots(others.count)) angewendet.")
    }
}

extension Shot {
    /// Why Autoframe was not sure, if the user can do something about it.
    var doubtInWords: String {
        for doubt in doubts {
            switch doubt {
            case .onlyOneFits: return "Zwei Motive, nur eins passt ins Bild"
            case .subjectLeaves: return "Das Motiv verlässt den Ausschnitt"
            case .seldomSeen: return "Das Motiv ist nur kurz zu sehen"
            default: continue
            }
        }
        return "Vielleicht passt hier eine andere Stelle besser"
    }

    /// How its Crop was found. None after the search for Cuts.
    var sign: ImageResource? {
        switch mode {
        case .autoframe: .iconAutoframe
        case .movement: .iconMovement
        case .manual: isChangedByHand ? .iconMove : nil
        }
    }

    /// The signs on its picture, for VoiceOver.
    var signsInWords: String {
        [isUnsure ? "Autoframe war hier unsicher" : mode == .autoframe ? "Autoframe" : mode == .movement ? "Bewegung" : nil, isChangedByHand ? "einzeln geändert" : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}
