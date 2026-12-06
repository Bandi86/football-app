import Foundation
import Testing
@testable import FootballAppCore

@Suite struct AutoRefreshPolicyTests {
    @Test func pastDayWithoutLiveMatchesStillRefreshes() {
        #expect(AutoRefreshPolicy.intervalSeconds(liveMatchCount: 0) == 300)
    }

    @Test func liveMatchesUseTheFasterInterval() {
        #expect(AutoRefreshPolicy.intervalSeconds(liveMatchCount: 1) == 60)
        #expect(AutoRefreshPolicy.intervalSeconds(liveMatchCount: 12) == 60)
    }

    @Test func invalidCountFallsBackToTheIdleInterval() {
        #expect(AutoRefreshPolicy.intervalSeconds(liveMatchCount: -1) == 300)
    }

    @Test func returningFromBackgroundRefreshesImmediately() {
        #expect(AutoRefreshPolicy.shouldRefreshOnActivation(
            from: .background, to: .active))
        #expect(AutoRefreshPolicy.shouldRefreshOnActivation(
            from: .inactive, to: .active))
    }

    @Test func noRefreshWhenAlreadyActiveOrWhenLeavingActive() {
        #expect(!AutoRefreshPolicy.shouldRefreshOnActivation(
            from: .active, to: .active))
        #expect(!AutoRefreshPolicy.shouldRefreshOnActivation(
            from: .active, to: .background))
        #expect(!AutoRefreshPolicy.shouldRefreshOnActivation(
            from: .background, to: .inactive))
    }

    /// Budapest 23:30 (22:30 UTC) még a mai nap, 00:30 (23:30 UTC) már a holnapi:
    /// a futó appnak ekkor kell átváltania, injektált idővel mérve.
    @Test func dayRolloverFollowsTheBudapestBoundary() {
        let before = ISO8601DateFormatter().date(from: "2026-12-03T22:30:00Z")!
        let after = ISO8601DateFormatter().date(from: "2026-12-03T23:30:00Z")!
        let selected = DayBoundary.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 3))!
        #expect(!AutoRefreshPolicy.shouldRollOverToToday(
            selectedDate: selected, knownToday: selected, now: before))
        #expect(AutoRefreshPolicy.shouldRollOverToToday(
            selectedDate: selected, knownToday: selected, now: after))
    }

    @Test func manuallySelectedPastDayIsNotOverwritten() {
        let now = ISO8601DateFormatter().date(from: "2026-12-04T08:00:00Z")!
        let past = DayBoundary.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 3))!
        #expect(!AutoRefreshPolicy.shouldRollOverToToday(
            selectedDate: past, knownToday: now, now: now))
    }

    @Test func manuallySelectedFutureDayIsNotOverwritten() {
        let now = ISO8601DateFormatter().date(from: "2026-12-03T08:00:00Z")!
        let future = DayBoundary.calendar.date(
            from: DateComponents(year: 2026, month: 12, day: 4))!
        #expect(!AutoRefreshPolicy.shouldRollOverToToday(
            selectedDate: future, knownToday: now, now: now))
    }
}
