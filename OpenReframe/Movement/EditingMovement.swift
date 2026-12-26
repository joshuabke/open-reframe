// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// What the Mode "Bewegung" adds to the editor: which end is picked, and what holds the Movement back.
extension Editing {
    /// The end that is moved and sized alone. Nil: both together.
    var end: Framing.End? { picked.flatMap { mode == .movement && $0.shot == shot.start ? $0.end : nil } }

    func chooseMovement() {
        let isNew = shot.framing(in: .movement) == nil, formula = project.project.formula
        change { [index] in $0.withMovement(at: index, with: formula) }
        // Or it looks again, for example because the video ran on into the next Shot.
        if isNew || project.autoframing.isMovementUnsearched(in: shot) { project.autoframing.findMovement(in: shot.frames) }
    }

    /// Shows the picture the end belongs to, so that the user sees what he puts the box around. Nil picks none, and the
    /// picture stays.
    func pick(_ end: Framing.End?) {
        guard mode == .movement else { return }
        picked = end.map { ($0, shot.start) }
        guard let end else { return }
        let time = shot.time(with: project.project.formula)
        pause()
        // The search may be a frame ahead of the pictures.
        player.show(min(end == .start ? time.lowerBound : time.upperBound, there.upperBound - 1))
    }

    /// By its button, which lets go of an end that is picked already.
    func switchEnd(_ end: Framing.End) {
        dropDragging()
        pick(self.end == end ? nil : end)
    }

    /// A single tap on the picture, on one of the boxes or beside them.
    func tapped(on end: Framing.End?) {
        if isMovementOpen, look == .whole, end != self.end { pick(end) }
    }

    func reverse() {
        change { [index] in $0.reversed(index) }
        picked = nil
        say("Start und Ende sind vertauscht.")
    }

    /// What VoiceOver calls the picture, and with it what its actions move.
    var nameOfCrop: LocalizedStringKey {
        switch (mode, end) {
        case (.movement, .start?): "Start der Bewegung in Shot \(index + 1)"
        case (.movement, .end?): "Ende der Bewegung in Shot \(index + 1)"
        case (.movement, nil): "Start und Ende der Bewegung in Shot \(index + 1)"
        default: "Ausschnitt von Shot \(index + 1)"
        }
    }

    /// The Crop those actions move. For both ends together the first one stands for them.
    var cropToMove: Crop {
        let ends = shot.ends(with: project.project.formula)
        return end == .end ? ends.end : ends.start
    }
}

extension MovementLimit {
    var words: LocalizedStringKey {
        switch self {
        case .tooShort: "Dieser Shot ist zu kurz für eine Bewegung"
        case .tooFast: "Gekürzt, damit es nicht zu schnell wird"
        case .edge: "Am Bildrand gekürzt"
        }
    }
}

extension Framing.End {
    var name: LocalizedStringKey { self == .start ? "Start" : "Ende" }
    var colour: Color { self == .start ? .movementStart : .movementEnd }
}
