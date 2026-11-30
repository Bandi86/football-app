import Foundation
import Testing
import FootballAppCore

/// A megjelenített végeredmény jelölése: hosszabbításnál a 120. perc állása
/// látszik, a jelzéssel együtt; rendes játékidőnél nincs jelzés.
@Suite struct ScoreDisplayTests {
    @Test func fullTimeOnlyHasNoNote() throws {
        let display = try #require(ScoreDisplay(
            homeFt: 2, awayFt: 1, homeEt: nil, awayEt: nil, homePens: nil, awayPens: nil
        ))
        #expect(display.text == "2 – 1")
        #expect(display.note == nil)
        #expect(display.accessibilityText == "2 – 1")
    }

    @Test func extraTimeShowsTheFinalScoreWithNote() throws {
        let display = try #require(ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 1, homePens: nil, awayPens: nil
        ))
        // Nem a rendes játékidő, hanem a hosszabbítás utáni állás.
        #expect(display.text == "2 – 1")
        #expect(display.note == "hosszabbítás után")
        #expect(display.accessibilityText == "2 – 1, hosszabbítás után")
    }

    @Test func penaltiesKeepTheExtraTimeScoreAndSaySo() throws {
        let display = try #require(ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 2, homePens: 4, awayPens: 3
        ))
        #expect(display.text == "2 – 2")
        #expect(display.note == "büntetők után")
    }

    @Test func extraTimeWithoutFullTimeStillDisplays() throws {
        let display = try #require(ScoreDisplay(
            homeFt: nil, awayFt: nil, homeEt: 3, awayEt: 2, homePens: nil, awayPens: nil
        ))
        #expect(display.text == "3 – 2")
        #expect(display.note == "hosszabbítás után")
    }

    @Test func missingScoresGiveNoDisplay() {
        #expect(ScoreDisplay(
            homeFt: nil, awayFt: nil, homeEt: 1, awayEt: nil, homePens: nil, awayPens: nil
        ) == nil)
        #expect(ScoreDisplay(
            homeFt: nil, awayFt: nil, homeEt: nil, awayEt: nil, homePens: nil, awayPens: nil
        ) == nil)
    }

    @Test func kindFollowsTheDisplayedScore() throws {
        let regular = try #require(ScoreDisplay(
            homeFt: 2, awayFt: 1, homeEt: nil, awayEt: nil, homePens: nil, awayPens: nil
        ))
        #expect(regular.kind == .regular)
        let extraTime = try #require(ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 1, homePens: nil, awayPens: nil
        ))
        #expect(extraTime.kind == .extraTime)
        let penalties = try #require(ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 2, homePens: 4, awayPens: 3
        ))
        #expect(penalties.kind == .penalties)
    }

    /// A kezdés-oszlop jelölése: nem minden lezárt meccs „FT”.
    @Test func finishLabelFollowsTheResultKind() throws {
        let regular = ScoreDisplay(
            homeFt: 2, awayFt: 1, homeEt: nil, awayEt: nil, homePens: nil, awayPens: nil
        )
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular) == "FT")

        let extraTime = ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 1, homePens: nil, awayPens: nil
        )
        #expect(ScoreDisplay.finishLabel(status: "finished", display: extraTime) == "ET")

        let penalties = ScoreDisplay(
            homeFt: 1, awayFt: 1, homeEt: 2, awayEt: 2, homePens: 4, awayPens: 3
        )
        #expect(ScoreDisplay.finishLabel(status: "finished", display: penalties) == "11-ES")

        // Megítélt meccs: a státusz dönt, az eredmény típusától függetlenül.
        #expect(ScoreDisplay.finishLabel(status: "awarded", display: regular) == "MEGÍTÉLT")

        // Lezárt meccs eredmény nélkül is „FT”, nem üres jelölés.
        #expect(ScoreDisplay.finishLabel(status: "finished", display: nil) == "FT")

        // Nem lezárt meccsnél nincs jelölés.
        for status in ["scheduled", "live", "halftime", "postponed", "canceled"] {
            #expect(ScoreDisplay.finishLabel(status: status, display: regular) == nil)
        }
    }

    /// A `decided_by` elsőbbséget élvez a pontszámból származtatott típushoz képest
    /// (a részletező így számolja), és a megítélt meccs mindig MEGÍTÉLT.
    @Test func decidedByOverridesTheScoreKind() throws {
        let regular = try #require(ScoreDisplay(
            homeFt: 2, awayFt: 1, homeEt: nil, awayEt: nil, homePens: nil, awayPens: nil
        ))
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular, decidedBy: "ft") == "FT")
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular, decidedBy: "et") == "ET")
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular, decidedBy: "pens") == "11-ES")
        #expect(ScoreDisplay.finishLabel(status: "awarded", display: regular, decidedBy: "pens") == "MEGÍTÉLT")
        // Ismeretlen/ hiányzó decided_by nál a pontszám természete dönt.
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular, decidedBy: nil) == "FT")
        #expect(ScoreDisplay.finishLabel(status: "finished", display: regular, decidedBy: "ismeretlen") == "FT")
    }
}
