import Foundation
import Testing
import FootballAppCore

/// A nap-kulcs és a léptetés szerződése: mindig Europe/Budapest szerint dönt,
/// a gép időzónájától függetlenül. A csomag két időzónában (America/Los_Angeles,
/// Pacific/Kiritimati) is lefut, és mindkettőben ugyanezt kell hoznia.
@Suite struct DayBoundaryTests {
    private func instant(_ value: String) -> Date {
        ISO8601DateFormatter().date(from: value)!
    }

    @Test func dayKeyFollowsTheBudapestDayEdge() {
        #expect(DayBoundary.dateKey(for: instant("2026-11-29T22:59:59Z")) == "2026-11-29")
        #expect(DayBoundary.dateKey(for: instant("2026-11-29T23:30:00Z")) == "2026-11-30")
    }

    /// Tavaszi óraátállítás: a léptetés naptári napot lép, nem 24 órát.
    @Test func dayStepSurvivesTheSpringDstShift() {
        let beforeShift = instant("2026-03-28T23:30:00Z")
        #expect(DayBoundary.dateKey(for: beforeShift) == "2026-03-29")
        #expect(DayBoundary.dateKey(for: DayBoundary.addingDays(-1, to: beforeShift)) == "2026-03-28")
        #expect(DayBoundary.dateKey(for: DayBoundary.addingDays(1, to: beforeShift)) == "2026-03-30")
    }

    /// Őszi óraátállítás: a helyi óra szerinti időpont megmarad.
    @Test func dayStepKeepsTheLocalWallClockTime() {
        let noon = DayBoundary.calendar.date(
            from: DateComponents(year: 2026, month: 10, day: 24, hour: 12)
        )!
        let next = DayBoundary.addingDays(1, to: noon)
        #expect(DayBoundary.calendar.component(.hour, from: next) == 12)
        #expect(DayBoundary.dateKey(for: next) == "2026-10-25")
    }

    @Test func areSameDayUsesTheBudapestBoundary() {
        let now = instant("2026-11-29T23:30:00Z")
        #expect(DayBoundary.isToday(now.addingTimeInterval(60), now: now))
        #expect(!DayBoundary.isToday(instant("2026-11-29T22:59:00Z"), now: now))
    }

    /// Az ops-összefoglaló `date` paramétere is Budapest-napot jelent az API-n.
    @Test func opsSummaryDateUsesTheBudapestDayKey() {
        let late = instant("2026-11-29T23:30:00Z")
        #expect(OpsFormatting.dateKey(late) == "2026-11-30")
        let options = OpsFormatting.summaryDateOptions(from: late)
        #expect(options.count == 7)
        #expect(options.map(\.key) == [
            "2026-11-30", "2026-11-29", "2026-11-28", "2026-11-27",
            "2026-11-26", "2026-11-25", "2026-11-24",
        ])
    }

    /// A kártya dátum- és óra-felirata ugyanazt a napot mutatja, mint a
    /// csoportfejléc: 23:30Z-kor Budapesten már másnap van. A két időzóna
    /// (Budapest és Los Angeles) szándékosan más napot ad ugyanarra a perc-re,
    /// hogy látszódjon: a felirat a DayBoundary naptárát követi, nem a gépét.
    @Test func cardLabelsFollowTheBudapestDayInTwoZones() {
        let lateNight = instant("2026-11-30T23:30:00Z")
        #expect(DayBoundary.dateKey(for: lateNight) == "2026-12-01")
        #expect(DayBoundary.shortDayLabel(for: lateNight) == "dec. 1.")
        #expect(DayBoundary.clockLabel(for: lateNight) == "00:30")

        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        #expect(DayBoundary.shortDayLabel(for: lateNight, timeZone: losAngeles) == "nov. 30.")
        #expect(DayBoundary.clockLabel(for: lateNight, timeZone: losAngeles) == "15:30")
        #expect(DayBoundary.dateKey(
            for: lateNight,
            using: {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = losAngeles
                return calendar
            }()
        ) == "2026-11-30")
    }

    /// A Budapest-nap és a kártya felirata akkor is egyezik, ha a gép más
    /// időzónában jár: a nap-határ tesztje a Kiritimati (+14) szélen is fut.
    @Test func cardLabelsAgreeWithTheGroupingDay() {
        for iso in ["2026-11-30T23:30:00Z", "2026-12-01T00:10:00Z"] {
            let kickoff = instant(iso)
            let day = DayBoundary.dateKey(for: kickoff)
            #expect(day == "2026-12-01", "\(iso) Budapesten december 1.")
            #expect(DayBoundary.shortDayLabel(for: kickoff) == "dec. 1.")
        }
    }

    /// A kártya kezdés-feliratának időzóna-jelölése ugyanaz, mint a hero és az
    /// adatlap megnevezése — nem budapesti megjelenítő zóna más szöveget ad.
    @Test func cardKickoffZoneLabelNamesBudapest() {
        #expect(DayBoundary.kickoffZoneLabel == "Budapest idő")
        #expect(DayBoundary.kickoffZoneLabel ==
                DetailPresentation.kickoffZoneLabel(DayBoundary.timeZone))
        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        #expect(DayBoundary.kickoffZoneLabel != DetailPresentation.kickoffZoneLabel(losAngeles))
        #expect(DetailPresentation.kickoffZoneLabel(losAngeles) == "helyi idő (America/Los_Angeles)")
    }
}
