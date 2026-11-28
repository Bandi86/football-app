import Testing
@testable import FootballAppCore

struct PlaceholderTeamRuleTests {
    @Test func detectsRankedAndTBDPlaceholders() {
        #expect(PlaceholderTeamRule.isPlaceholder("4th ranked"))
        #expect(PlaceholderTeamRule.isPlaceholder("5th ranked"))
        #expect(PlaceholderTeamRule.isPlaceholder("TBD Home"))
        #expect(PlaceholderTeamRule.isPlaceholder("TBD Away"))
        #expect(PlaceholderTeamRule.isPlaceholder(" tbd "))
        #expect(PlaceholderTeamRule.isPlaceholder("To Be Determined"))
    }

    @Test func leavesRealTeamNamesAlone() {
        #expect(!PlaceholderTeamRule.isPlaceholder("Ferencváros"))
        #expect(!PlaceholderTeamRule.isPlaceholder("Stade de Reims"))
        #expect(!PlaceholderTeamRule.isPlaceholder(""))
        #expect(PlaceholderTeamRule.note(home: "Ferencváros", away: "Újpest") == nil)
    }

    @Test func flagsPairWhenEitherSideIsAPlaceholder() {
        #expect(PlaceholderTeamRule.note(home: "5th ranked", away: "4th ranked")
                == "pár még eldőltlen")
        #expect(PlaceholderTeamRule.note(home: "TBD Home", away: "Stade de Reims")
                == "pár még eldőltlen")
    }

    @Test func matchCardLabelSpeaksUnresolvedPair() {
        let label = AccessibilityLabels.matchCardLabel(
            home: "5th ranked", away: "4th ranked", time: "", status: "scheduled",
            homeScore: nil, awayScore: nil, publishState: .provisionalPublish,
            dayLabel: "nov. 28.", kickoffNote: "időpont egyeztetés alatt"
        )
        #expect(label.contains("5th ranked – 4th ranked"))
        #expect(label.contains("pár még eldőltlen"))
        #expect(label.contains("időpont egyeztetés alatt"))

        let real = AccessibilityLabels.matchCardLabel(
            home: "Ferencváros", away: "Újpest", time: "18:00", status: "scheduled",
            homeScore: nil, awayScore: nil, publishState: .verifiedPublish
        )
        #expect(!real.contains("pár még eldőltlen"))
    }
}
