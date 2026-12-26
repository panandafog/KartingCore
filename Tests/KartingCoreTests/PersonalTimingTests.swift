import Foundation
import KartingCore
import Testing

struct PersonalTimingTests {
    @Test func lapCorrectionsUseTheLastValidReadingForEachLap() throws {
        var feed = TimingLiveState(track: .premium)
        let now = Date(timeIntervalSince1970: 100)
        let frame = """
        {"id":20,"mode":0,"drivers":[{"driver":{"id":1},"position":2,"laps":[
        {"number":1,"time":33000},{"number":3,"time":30000,"gapTime":500},
        {"number":2,"time":32000},{"number":3,"time":31500,"gapTime":750},null]}]}
        """
        let initial = feed.apply(frame, now: now)
        let row = try #require(initial?.drivers.first)
        #expect(row.lastLap == 31500 && row.bestLap == 31500)
        #expect(row.leaderGap == .milliseconds(750))
        #expect(row.previousLap == 32000 && row.lapBeforePrevious == 33000)
        let patch = #"{"id":20,"drivers":[{"driver":{"id":1},"laps":[{"number":4,"time":32500}]}]}"#
        let next = feed.apply(patch, now: now)
        #expect(next?.drivers.first?.previousLap == row.lastLap)
    }

    @Test func missingLapsAreNotSubstitutedWithOlderOnes() {
        var feed = TimingLiveState(track: .drive)
        let frame = """
        {"id":8,"drivers":[{"driver":{"id":3},"laps":[{"number":1,"time":31234},{"number":4,"time":31000}]}]}
        """
        let start = feed.apply(frame, now: .now)
        #expect(start?.drivers.first?.previousLap == nil)
        let patch = #"{"id":8,"drivers":[{"driver":{"id":3},"laps":[{"number":3,"time":31500}]}]}"#
        let next = feed.apply(patch, now: .now)
        #expect(next?.drivers.first?.lastLap == 31000)
        #expect(next?.drivers.first?.previousLap == 31500)
        #expect(next?.drivers.first?.lapBeforePrevious == nil)
        #expect(next?.lastNewLap == nil)
    }

    @Test func primoRequiresUniqueRowAndPublishedMemberInThisHeat() throws {
        let row = LiveDriver(id: "r12", name: "  Blue ")
        let heat = LiveRace(id: "heat", name: "", drivers: [row])
        let candidate = try #require(PrimoLiveCandidate(race: heat, nickname: "blue", member: "123"))
        #expect(candidate.rowID == "r12")
        #expect(candidate.verified(by: nil) == nil)
        #expect(candidate.verified(by: "12") == nil)
        let identity = PersonalTiming.Identity(verifiedPrimo: candidate.verified(by: "123"))
        #expect(PersonalTiming.match(in: heat, track: .primo, origin: .standard, links: LiveBoardLinks(), identity: identity) == row)
        let next = LiveRace(id: "next", name: "", drivers: [row])
        #expect(PersonalTiming.match(in: next, track: .primo, origin: .standard, links: LiveBoardLinks(), identity: identity) == nil)
        for other in [LiveDriver(id: "r13", name: "BLUE"), LiveDriver(id: "12", name: "Red")] {
            let conflict = LiveRace(id: "heat", name: "", drivers: [row, other])
            #expect(PrimoLiveCandidate(race: conflict, nickname: "Blue", member: "123") == nil)
        }
        #expect(PrimoLiveCandidate(race: heat, nickname: nil, member: "123") == nil)
        #expect(PrimoLiveCandidate(race: heat, nickname: "Blue", member: "") == nil)
    }

    @Test func personalIDsAreScopedToFeedAndClub() {
        let archive = TimingProfileReference(track: .drive, kind: .driver, id: 21)
        let race = LiveRace(name: "Heat", drivers: [LiveDriver(id: "21")])
        let identity = PersonalTiming.Identity(archive: archive)
        func lookup(_ track: RaceTrack, publicBoard: Bool) -> LiveDriver? {
            PersonalTiming.match(in: race, track: track, origin: .standard, links: LiveBoardLinks(),
                                 identity: identity, publicBoard: publicBoard)
        }
        #expect(lookup(.drive, publicBoard: true)?.id == "21")
        #expect(lookup(.drive, publicBoard: false) == nil)
        #expect(lookup(.premium, publicBoard: true) == nil)
    }

    @Test func requireUniqueAccountAndKart() {
        let me = LiveDriver(id: "kart:3:0", name: "Pilot", kart: "3", activityBoxPersonID: "123")
        func match(_ rows: [LiveDriver]) -> LiveDriver? {
            PersonalTiming.match(in: LiveRace(id: "88", name: "", drivers: rows), track: .premium,
                                 origin: .activityBox, links: LiveBoardLinks(), identity: .init(person: "123"))
        }
        #expect(match([me]) == me)
        #expect(match([me, LiveDriver(id: "2", kart: "3")]) == nil)
        #expect(match([me, LiveDriver(id: "2", activityBoxPersonID: "123")]) == nil)
        #expect(match([LiveDriver(id: "123", name: "Pilot", diagnosticWebMemberID: "123")]) == nil)
    }

    @Test func intervalsRequireAdjacentPositionsOnTheSameLap() {
        var feed = TimingLiveState(track: .drive)
        let frame = """
        {"id":20,"mode":0,"drivers":[
        {"driver":{"id":1},"position":1,"laps":[{"number":3,"time":32123}]},
        {"driver":{"id":2},"position":2,"laps":[{"number":3,"time":32400,"gapTime":780}]},
        {"driver":{"id":3},"position":3,"laps":[{"number":3,"time":33000,"gapTime":1280}]}]}
        """
        let now = Date()
        let race = feed.apply(frame, now: now)
        #expect(race?.drivers.last?.interval == .milliseconds(500))
        let patch = """
        {"id":20,"drivers":[{"driver":{"id":1},"position":1,"laps":[{"number":4,"time":32000}]}]}
        """
        let update = feed.apply(patch, now: now)
        #expect(update?.drivers.count == 3)
        #expect(update?.drivers.allSatisfy { $0.interval == nil } == true)
    }

    @Test func estimatesResetOnNewLapAndHeat() {
        let now = Date(timeIntervalSince1970: 1000)
        var estimates = LiveLapEstimates()
        func heat(_ id: String, _ laps: Int, _ flag: LiveRace.Phase = .running) -> LiveRace {
            LiveRace(id: id, name: "Race", drivers: [LiveDriver(id: "1", laps: laps, lastLap: 30000)],
                     flag: flag, progress: .elapsed(seconds: 67))
        }
        estimates.update(heat("a", 2), at: now)
        #expect(estimates.initialLapStarts["1"] == now.addingTimeInterval(-7))
        estimates.update(heat("a", 2), at: now.addingTimeInterval(4))
        #expect(estimates.initialLapStarts["1"] == now.addingTimeInterval(-7))
        estimates.update(heat("a", 3), at: now.addingTimeInterval(23))
        #expect(estimates.initialLapStarts["1"] == now.addingTimeInterval(23))
        estimates.update(heat("b", 2), at: now.addingTimeInterval(100))
        #expect(estimates.initialLapStarts["1"] == now.addingTimeInterval(93))
        estimates.update(heat("b", 2, .finished), at: now)
        #expect(estimates.initialLapStarts.isEmpty && estimates.typicalLapDuration == nil)
    }

    @Test func avoidComparingSkippedLapsOrFollowingAnotherHeat() {
        let now = Date()
        var laps = DriverDisplayLaps()
        let row = LiveDriver(id: "1", laps: 1, lastLap: 30100, bestLap: 30100)
        laps.update(row, at: now)
        laps.update(LiveDriver(id: "1", laps: 2, lastLap: 30000, bestLap: 30000), at: now)
        #expect(laps.delta == -100 && laps.record)
        laps.update(LiveDriver(id: "1", laps: 4, lastLap: 31200), at: now)
        #expect(laps.delta == nil)
        var race = LiveRace(name: "Heat", drivers: [row], startedAt: now)
        let target = DriverDisplayTarget(driver: row, race: race, origin: .standard)
        #expect(target.resolve(race, origin: .activityBox) == nil)
        race.startedAt = now.addingTimeInterval(600)
        #expect(target.resolve(race, origin: .standard) == nil)
    }
}
