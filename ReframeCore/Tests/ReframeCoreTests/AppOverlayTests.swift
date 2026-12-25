// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import ReframeCore
import Testing

struct AppOverlayTests {
    /// Left, top, right and bottom of a part. A text only has a beginning or a middle, its width depends on the font.
    private func edges(_ part: AppOverlay.Part) -> (left: Double, top: Double, right: Double, bottom: Double) {
        switch part {
        case .symbol(_, let x, let y, let size): (x - size / 2, y - size / 2, x + size / 2, y + size / 2)
        case .text(_, let x, let y, let size, _, _, _): (x, y - size / 2, x, y + size / 2)
        case .box(let x, let y, let width, let height, _, _): (x - width / 2, y - height / 2, x + width / 2, y + height / 2)
        }
    }

    @Test(arguments: AppOverlay.allCases) func liesInThePicture(_ app: AppOverlay) {
        #expect(app.parts.count > 10)
        for part in app.parts {
            let edges = edges(part)
            #expect(edges.left >= 0 && edges.top >= 0 && edges.right <= AppOverlay.width && edges.bottom <= AppOverlay.height, "\(part)")
        }
    }

    /// What the services themselves say advertisers can rely on, see `docs/architecture.md`. If a part lies in there, its
    /// place is wrong.
    @Test(arguments: zip(AppOverlay.allCases, [
        (left: 120.0, top: 240.0, right: 780.0, bottom: 1260.0),
        (left: 65, top: 269, right: 853, bottom: 1248),
        (left: 65, top: 269, right: 853, bottom: 1248),
        (left: 48, top: 288, right: 888, bottom: 1248),
    ])) func keepsOutOfTheSafeZone(_ app: AppOverlay, _ zone: (left: Double, top: Double, right: Double, bottom: Double)) {
        for part in app.parts {
            let edges = edges(part)
            #expect(edges.right <= zone.left || edges.left >= zone.right || edges.bottom <= zone.top || edges.top >= zone.bottom, "\(part)")
        }
    }

    @Test func onlyInTheShapeOfTheseApps() {
        #expect(AppOverlay.isPossible(in: .portrait))
        #expect(AppOverlay.isPossible(in: TargetRatio(18, 32)!))
        for ratio in TargetRatio.presets where ratio != .portrait { #expect(!AppOverlay.isPossible(in: ratio)) }
        #expect(!AppOverlay.isPossible(in: TargetRatio(9, 17)!))
    }

    /// The choice is kept by these names on the phones of the users.
    @Test func keepsItsNames() {
        #expect(AppOverlay.allCases.map(\.rawValue) == ["tiktok", "instagram", "facebook", "youtube"])
    }
}
