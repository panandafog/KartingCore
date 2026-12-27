import Foundation
import KartingCore
import Testing

struct LiveStandingsTests {
    let start = Date(timeIntervalSince1970: 1_000)
    let front = LiveDriver(id: "a", position: 1, laps: 6)
    let middle = LiveDriver(id: "b", position: 2, laps: 6, leaderGap: .milliseconds(700))
    let back = LiveDriver(id: "c", position: 3, laps: 6, leaderGap: .milliseconds(2_100))

    @Test func yellowMeansTheLatestCountedPassingOnly() throws {
        func binary(_ ms: UInt32, flags: UInt32) -> Data {
            let words: [UInt32] = [0, 1, 1, 0, 0, 0, 0, 0, 30_000, ms, 0, flags, 0]
            return words.map(\.littleEndian).withUnsafeBytes { Data($0) }
        }
        let caution = binary(10_000, flags: 4)
        let deleted = binary(11_000, flags: 1 << 20)
        let later = binary(12_000, flags: 0)
        let first = try #require(KartChronoParser.latestPassing(caution + deleted))
        #expect(first.date == Date(timeIntervalSince1970: 10))
        #expect(first.underYellow)
        #expect(KartChronoParser.latestPassing(later + caution)?.underYellow == false)
        #expect(KartChronoParser.latestPassing(binary(9_000, flags: 5)) == nil)
        #expect(KartChronoParser.latestPassing(caution.dropLast()) == nil)
    }

    @Test func missingStartDoesNotCarryLapHistoryAcrossHeats() throws {
        func frame(_ laps: Int, after previous: LiveRace?, offset: Double) throws -> LiveRace {
            let raw = #"{"S":1,"T":0,"N":"Heat","D":[{"D":12,"N":"A","K":"4","T":33012,"L":\#(laps)}]}"#
            let snapshot = try #require(ActivityBoxLiveSnapshot.decode(Data(raw.utf8)))
            return snapshot.race(at: start.addingTimeInterval(offset), previous: previous)
        }
        let grid = try frame(1, after: nil, offset: 0)
        let first = try frame(2, after: grid, offset: 33)
        #expect(first.lastNewLap == start.addingTimeInterval(33))
        #expect(first.sessionKey == grid.sessionKey)
        let next = try frame(1, after: first, offset: 120)
        #expect(next.lastNewLap == nil)
        #expect(next.drivers.first?.lapStartedAt == nil)
        #expect(next.sessionKey != first.sessionKey)
        #expect(next.id == first.id)
    }

    @Test(arguments: [nil, "", "0", "0:Heat"] as [String?])
    func titleOnlyHeatsSurviveGridAndFinishButNotRestart(_ id: String?) {
        var grid = LiveRace(id: id, name: "Heat", drivers: [middle], flag: .waiting)
        grid.identifySession(after: nil, at: start)
        let target = DriverDisplayTarget(driver: middle, race: grid, origin: .standard)
        var first = LiveRace(id: id, name: "Heat", drivers: [middle], flag: .running, startedAt: start.addingTimeInterval(2))
        first.identifySession(after: grid, at: start.addingTimeInterval(3))
        #expect(target.resolve(first, origin: .standard) == middle)
        var finish = LiveRace(id: id, name: "Heat", drivers: [middle], flag: .finished)
        finish.identifySession(after: first, at: start.addingTimeInterval(100))
        #expect(target.resolve(finish, origin: .standard) == middle)
        var next = first
        next.identifySession(after: finish, at: start.addingTimeInterval(200))
        #expect(next.id == id)
        #expect(next.sessionKey != first.sessionKey)
        #expect(target.resolve(next, origin: .standard) == nil)
    }

    @Test func resetWithoutAFinishDoesNotReuseALocalTarget() {
        var first = LiveRace(id: "0:Heat", name: "Heat", drivers: [front, middle], flag: .running)
        first.identifySession(after: nil, at: start)
        var partial = LiveRace(name: "Heat", drivers: [LiveDriver(id: "late", laps: 1)])
        partial.identifySession(after: first, at: start.addingTimeInterval(1))
        #expect(LiveHeat(first) == LiveHeat(partial))
        var next = LiveRace(id: "0:Heat", name: "Heat", drivers: [LiveDriver(id: "b", laps: 1)], flag: .running)
        next.identifySession(after: first, at: start.addingTimeInterval(40))
        #expect(LiveHeat(next) != LiveHeat(first))
        var later = next
        later.identifySession(after: next, at: start.addingTimeInterval(80))
        #expect(LiveHeat(later) == LiveHeat(next))
    }

    @Test func publishedIdentityWinsAndDifferentReportedStartsSeparateLocalHeats() {
        var first = LiveRace(id: "42", name: "Heat", drivers: [front], flag: .finished)
        first.identifySession(after: nil, at: start)
        var update = LiveRace(id: "42", name: "Edited", drivers: [], flag: .snapshot)
        update.identifySession(after: first, at: start.addingTimeInterval(10))
        #expect(update.sessionKey == "42")
        #expect(LiveHeat(first) == LiveHeat(update))
        var local = LiveRace(name: "Heat", drivers: [front], startedAt: start)
        local.identifySession(after: nil, at: start)
        var later = local
        later.startedAt = start.addingTimeInterval(10)
        later.identifySession(after: local, at: start.addingTimeInterval(12))
        #expect(LiveHeat(local) != LiveHeat(later))
    }

    @Test func freshnessRequiresARecentSnapshotAndRecentTiming() {
        var race = LiveRace(name: "Heat", drivers: [front], flag: .running, lastPassingAt: start)
        #expect(!race.hasFreshStandings(receivedAt: nil, at: start))
        #expect(race.hasFreshStandings(receivedAt: start, at: start.addingTimeInterval(89)))
        #expect(!race.hasFreshStandings(receivedAt: start, at: start.addingTimeInterval(90)))
        #expect(!race.hasFreshStandings(receivedAt: start.addingTimeInterval(6), at: start))
        let now = start.addingTimeInterval(180)
        #expect(!race.hasFreshStandings(receivedAt: now, at: now))
        race.flag = .finished
        #expect(race.hasFreshStandings(receivedAt: now, at: now))
    }

    @Test func adjacentIntervalsUsePositionsAndIgnoreArrayOrder() {
        var race = LiveRace(name: "Heat", drivers: [middle, back, front], ranking: .position)
        #expect(race.intervals(for: middle).ahead == 700)
        #expect(race.intervals(for: middle).behind == 1_400)
        #expect(race.intervals(for: front).ahead == nil)
        #expect(race.intervals(for: back).behind == nil)
        race.ranking = .bestLap
        #expect(race.intervals(for: middle).ahead == nil)
        #expect(race.intervals(for: middle).behind == nil)
    }

    @Test func neverInventTimeFromLapsAmbiguousOrMalformedGaps() {
        func gap(_ row: LiveDriver, _ extra: [LiveDriver] = []) -> Int? {
            LiveRace(name: "Heat", drivers: [front, middle, row] + extra).intervals(for: middle).behind
        }
        var other = back
        #expect(gap(other, [other]) == nil)
        #expect(gap(other, [middle]) == nil)
        #expect(gap(other, [LiveDriver(id: middle.id, position: 4)]) == nil)
        other.leaderGap = .milliseconds(600)
        #expect(gap(other) == nil)
        for invalid in [LiveGap.sectors(1), .laps(1), .milliseconds(0), .milliseconds(Int.min)] {
            other.interval = invalid
            #expect(gap(other) == nil)
        }
        other.interval = .milliseconds(345)
        #expect(gap(other) == 345)
        other.laps = 5
        #expect(gap(other) == nil)
        other.position = Int.max
        #expect(gap(other) == nil)
    }
}
