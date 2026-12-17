import Testing
import FootballAppCore

@Suite struct OpsPollingPolicyTests {
    @Test func activeIssuesTabRefreshesStatusSummaryAndIssuesOnly() {
        let resources = OpsPollingPolicy.resources(forTab: "issues", phase: .active)
        #expect(resources == [.status, .summary, .issues])
        #expect(!resources.contains(.sources))
        #expect(!resources.contains(.audit))
        #expect(!resources.contains(.system))
    }

    @Test func eachTabRefreshesOnlyItsOwnResource() {
        #expect(OpsPollingPolicy.resources(forTab: "sources", phase: .active)
            == [.status, .summary, .sources])
        #expect(OpsPollingPolicy.resources(forTab: "quality", phase: .active)
            == [.status, .summary, .system],
            "az Adatminőség a withheld bontást a rendszer-aggregátumból olvassa")
        #expect(OpsPollingPolicy.resources(forTab: "system", phase: .active)
            == [.status, .summary, .system])
        #expect(OpsPollingPolicy.resources(forTab: "audit", phase: .active)
            == [.status, .summary, .audit])
    }

    @Test func unknownTabRefreshesOnlySharedResources() {
        #expect(OpsPollingPolicy.resources(forTab: "ismeretlen", phase: .active)
            == [.status, .summary])
    }

    @Test func backgroundAndInactiveStopPolling() {
        #expect(OpsPollingPolicy.resources(forTab: "issues", phase: .background).isEmpty)
        #expect(OpsPollingPolicy.resources(forTab: "issues", phase: .inactive).isEmpty)
    }

    @Test func baseIntervalIsSixtySeconds() {
        #expect(OpsPollingPolicy.intervalSeconds == 60)
    }
}
