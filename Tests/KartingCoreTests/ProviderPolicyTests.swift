import Foundation
import KartingCore
import Testing

struct ProviderPolicyTests {
    @Test func driveKeepsTheOriginalIDNamespace() {
        var heat = HeatSummary(id: 8, name: "Heat", date: "", time: "", driverCount: nil)
        #expect(RaceTrack.drive.historyArchive == .kartChrono)
        #expect(RaceTrack.drive.archive(for: heat) == .timing)
        heat.source = .kartChronoArchive
        #expect(RaceTrack.drive.archive(for: heat) == .kartChrono)
        #expect(TimingRoutes.kartChronoResults(8).absoluteString.hasSuffix("/archive/?runId=8"))
        #expect(TimingRoutes.results(on: .drive, id: 8).path == "/tracks/drive/heats/8")
        #expect(RaceTrack.primo.catalogArchive == .kartCenter)
    }

    @Test func selectFeedByCapabilities() {
        for track in RaceTrack.allCases {
            let plan = LiveFeedPlan(track: track, preferActivityBox: true, supportsKartChronoLive: true)
            #expect((plan.primary == .activityBox) == track.usesActivityBox)
            #expect((plan.fallback == .publicBoard) == track.usesActivityBox)
            let standard = LiveFeedPlan(track: track, preferActivityBox: false, supportsKartChronoLive: false)
            #expect(standard.primary == (track == .primo ? .apex : .publicBoard))
            #expect(standard.fallback == nil)
        }
        #expect(LiveFeedPlan(track: .drive, preferActivityBox: true, supportsKartChronoLive: true).primary == .kartChrono)
    }

    @Test func paginationStopsAndDeduplicatesAtBoundary() {
        for cursor in [-1, 0, 100, 101] {
            #expect(ArchivePage(days: [], nextCursor: cursor, before: 100).nextCursor == nil)
        }
        func heat(_ id: Int) -> HeatSummary { .init(id: id, name: "", date: "", time: "", driverCount: nil) }
        let older = ArchivePage(days: [RaceDay(id: "A", heats: [heat(3), heat(2)]),
                                       RaceDay(id: "B", heats: [heat(1)])], nextCursor: 99, before: 100)
        #expect(older.nextCursor == 99)
        let days = older.appending(to: [RaceDay(id: "A", heats: [heat(3)])])
        #expect(days.map { $0.heats.map(\.id) } == [[3, 2], [1]])
    }

    @Test func limitRetriesAndKeepCredentialsOnTransientFailures() {
        #expect(ReadPolicy.action(status: 401, authenticated: true) == .renewSession)
        #expect(ReadPolicy.action(status: 401) == .stop)
        for status in [401, 403, 429, 503] {
            #expect(ReadPolicy.action(status: status, authenticated: true, retried: true) == .stop)
            #expect(!ReadPolicy.canSwitchFormat(status: status, malformed: true))
        }
        for status in [403, 404, 429, 503] {
            #expect(!ReadPolicy.rejectsCode(status: status, renewing: true))
        }
        #expect(ReadPolicy.action(status: 503) == .retry)
        #expect(ReadPolicy.action(status: nil, transientNetworkFailure: true) == .retry)
        #expect(ReadPolicy.action(status: 403, transientNetworkFailure: true) == .stop)
        #expect(ReadPolicy.canSwitchFormat(status: 406, malformed: false))
        #expect(ReadPolicy.canSwitchFormat(status: nil, malformed: true))
        #expect(!ReadPolicy.canSwitchFormat(status: nil, malformed: false))
    }

    @Test func frozenRunningBoardKeepsResultsWithoutLapProgress() {
        let start = Date(timeIntervalSince1970: 1000)
        var race = LiveRace(name: "Heat", drivers: [], flag: .running, lastPassingAt: start)
        #expect(!race.timingIsStale(at: start.addingTimeInterval(179)))
        let now = start.addingTimeInterval(180)
        #expect(race.timingIsStale(at: now))
        #expect(!race.supportsLapProgress(at: now))
        race.lastSessionAt = now
        #expect(!race.timingIsStale(at: now))
        race.flag = .finished
        #expect(race.timingExpiresAt == nil)
    }
}
