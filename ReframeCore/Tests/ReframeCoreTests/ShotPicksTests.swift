// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Testing
@testable import ReframeCore

/// What a tap picks in the overview, and which Shot its large button opens.
struct ShotPicksTests {
    var picks = ShotPicks()

    /// "Einzeln" begins with the Shot the editor has shown. Nobody has picked it, so the first tap on another one is for that one alone.
    @Test mutating func theFirstTapReplacesASuggestion() {
        picks.suggest(0)
        #expect(picks.shots == [0] && picks.last == nil)
        picks.tap(20)
        #expect(picks.shots == [20] && picks.last == 20)
        // From then on they add up.
        picks.tap(0)
        #expect(picks.shots == [20, 0] && picks.last == 0)
        picks.tap(20)
        #expect(picks.shots == [0] && picks.last == 20)
    }

    @Test mutating func aTapOnTheSuggestionKeepsIt() {
        picks.suggest(0)
        picks.tap(0)
        #expect(picks.shots == [0] && picks.last == 0)
        picks.tap(20)
        #expect(picks.shots == [0, 20])
        // Only the second tap takes it out.
        picks.tap(0)
        #expect(picks.shots == [20])
    }

    /// Whoever moves the suggested one, and takes that back or not, has still picked nothing.
    @Test mutating func movingASuggestionPicksNothing() {
        picks.suggest(0)
        picks.move(at: 0)
        #expect(picks.isSuggested)
        picks.tap(20)
        #expect(picks.shots == [20])
    }

    /// With a Group picked in "Ähnliche" there is no suggestion in "Einzeln", and taps add to it.
    @Test mutating func whatTheUserHasPickedStays() {
        picks.suggest(10)
        picks.pick([0, 20, 50], tapped: 20)
        #expect(!picks.isSuggested && picks.last == 20)
        picks.tap(30)
        #expect(picks.shots == [0, 20, 50, 30])
        picks.clear()
        #expect(picks == ShotPicks())
    }

    /// The large button opens the Shot under the finger, and the same ones stay picked.
    @Test mutating func aDragNamesItsShot() {
        picks.pick([0, 20, 50], tapped: 20)
        picks.move(at: 50)
        #expect(picks.last == 50 && picks.shots == [0, 20, 50])
        // One that is not picked does not move.
        picks.move(at: 30)
        #expect(picks.last == 50)
    }
}
