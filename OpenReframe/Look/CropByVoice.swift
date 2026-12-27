// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import SwiftUI

/// What fingers do on a picked picture in the overview, for VoiceOver. The picture is still a button, so the zoom has actions, too.
struct MovingByVoice: ViewModifier {
    /// Nil if it cannot be moved right now.
    let moving: Moving?
    /// The first frame of the Shot in the picture.
    let shot: Int

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if let moving {
                Button("Nach links") { moving.at(shot).move(x: -0.05, y: 0) }
                Button("Nach rechts") { moving.at(shot).move(x: 0.05, y: 0) }
                Button("Nach oben") { moving.at(shot).move(x: 0, y: -0.05) }
                Button("Nach unten") { moving.at(shot).move(x: 0, y: 0.05) }
                Button("Vergrößern") { moving.at(shot).zoom(by: 0.1) }
                Button("Verkleinern") { moving.at(shot).zoom(by: -0.1) }
                Button("Zoom zurücksetzen") { moving.at(shot).resetZoom() }
            }
        }
    }
}

/// What fingers do on a picture, for VoiceOver: moving in small steps, and the zoom.
struct CropByVoice: ViewModifier {
    let name: LocalizedStringKey
    let zoom: Double
    /// None if it stands for several.
    var crop: Crop?
    /// By shares of the displayed picture.
    let move: (_ x: Double, _ y: Double) -> Void
    let zoomBy: (Double) -> Void
    let reset: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(["Zoom " + Texts.zoom(zoom), place].compactMap(\.self).joined(separator: ", "))
            .accessibilityHint("Streiche nach oben oder unten für den Zoom. Verschieben geht über die Aktionen.")
            .accessibilityAdjustableAction { zoomBy($0 == .increment ? 0.1 : -0.1) }
            .accessibilityAction(named: "Nach links") { move(-0.05, 0) }
            .accessibilityAction(named: "Nach rechts") { move(0.05, 0) }
            .accessibilityAction(named: "Nach oben") { move(0, -0.05) }
            .accessibilityAction(named: "Nach unten") { move(0, 0.05) }
            .accessibilityAction(named: "Zoom zurücksetzen", reset)
    }

    private var place: String? {
        crop.map { "Mitte bei \(Texts.percent($0.cx)) von links und \(Texts.percent($0.cy)) von oben" }
    }
}
