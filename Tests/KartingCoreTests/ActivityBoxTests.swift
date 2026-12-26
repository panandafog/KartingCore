import Foundation
import KartingCore
import Testing

struct ActivityBoxTests {
    @Test func historyAndProtocol() throws {
        let data = Data(#"[{"id":"a","finishPosition":1,"bestTimeMs":33004,"winner":"P","winnerPersonId":63000000000000001},{"id":"a"}]"#.utf8)
        let history = try ActivityBoxRaceSummary.decodeList(data)
        #expect(history.count == 1)
        let race = try #require(history.first)
        let session = Data(#"[{"id":"x","position":1,"alias":"P"},{"id":"y","position":2,"alias":"B"}]"#.utf8)
        let details = Data(#"{"id":"a","participants":[{"id":"y","position":2,"alias":"B","personId":"99"},{"id":"z","position":3}]}"#.utf8)
        let laps = Data(#"[{"participantId":"x","lapNumber":1,"LapTimeMs":33004,"kartNumber":7}]"#.utf8)
        let heat = try ActivityBoxRaceParser.details(race, results: session, laps: laps, history: details)
        #expect(heat.drivers.map(\.activityBoxPersonID) == ["63000000000000001", "99", nil])
        #expect(heat.drivers.first?.kartForBestLap == "7")
        #expect(race.personalDriver(in: heat) == heat.drivers.first?.id)
        let other = Data(#"{"id":"b","participants":[{"id":"y","position":2,"alias":"B","personId":"99"}]}"#.utf8)
        let result = try ActivityBoxRaceParser.details(race, results: session, laps: nil, history: other)
        #expect(result.drivers.last?.activityBoxPersonID == nil)
        #expect(result.lapDataUnavailable)
    }

    @Test func matchRequiresUniqueEvidenceInClub() throws {
        let laps = (1...4).map { LapResult(id: $0, number: $0, time: 33000 + $0) }
        var driver = DriverResult(id: 1, position: "2", name: "R", kart: "4", laps: 4, bestLap: "33.001",
                                  profile: TimingProfileReference(track: .revo, kind: .driver, id: 8), lapResults: laps)
        let finish = try #require(PilotRaceMatch.Finish(driver))
        let finishes = [1: finish]
        #expect(PilotRaceMatch.resolve(finishes, in: [[driver]], on: .premium).isEmpty)
        #expect(PilotRaceMatch.resolve(finishes, in: [[driver], [driver]], on: .revo).isEmpty)
        #expect(PilotRaceMatch.resolve([1: finish, 2: finish], in: [[driver]], on: .revo).isEmpty)
        #expect(PilotRaceMatch.resolve(finishes, in: [[driver]], on: .revo, alignedStarts: [])[1]?.profile?.id == 8)
        driver.lapResults.remove(at: 1)
        #expect(PilotRaceMatch.resolve(finishes, in: [[driver]], on: .revo, alignedStarts: []).isEmpty)
        #expect(PilotRaceMatch.resolve(finishes, in: [[driver]], on: .revo, alignedStarts: [0]).count == 1)
    }

    @Test func reusingADriverSlotDoesNotTransferLapProgressOrKartSamples() throws {
        let now = Date(timeIntervalSince1970: 100)
        func snapshot(_ person: Int, laps: Int) throws -> ActivityBoxLiveSnapshot {
            let frame = #"{"S":1,"T":1,"D":[{"D":12,"N":"A","K":"4","T":33012,"L":\#(laps),"personId":\#(person)}]}"#
            return try #require(ActivityBoxLiveSnapshot.decode(Data(frame.utf8)))
        }
        let first = try snapshot(100, laps: 1)
        let second = try snapshot(100, laps: 2)
        let current = second.race(at: now, previous: first.race(at: now))
        #expect(current.drivers.first?.lapStartedAt == now)
        let replacement = try snapshot(200, laps: 3)
        let next = replacement.race(at: now.addingTimeInterval(30), previous: current)
        #expect(next.drivers.first?.lapStartedAt == nil)
        #expect(next.lastNewLap == now)
        #expect(replacement.kartSamples(after: second) == nil)
    }

    @Test func isolatedTimingAndFreshLinks() throws {
        let now = Date(timeIntervalSince1970: 100)
        let raw = Data(#"{"S":1,"T":1,"D":[{"D":12,"N":"A","P":1,"K":"4","T":33012,"B":33012,"L":1}]}"#.utf8)
        let primary = try #require(ActivityBoxLiveSnapshot.decode(raw)).race(at: now)
        var stream = TimingLiveState(track: .revo)
        let first = #"{"track":"revo","id":9,"drivers":[{"driver":{"name":"A","id":4},"number":4,"laps":[{"number":1,"time":33012}]}]}"#
        let archiveFrame = stream.apply(first, now: now)
        let archive = try #require(archiveFrame)
        var links = LiveBoardLinks()
        links.update(primary: primary, secondary: archive, track: .revo)
        let row = try #require(primary.drivers.first)
        #expect(links.pilot(for: row, in: primary.id)?.reference.id == 4)
        let delta = #"{"id":9,"drivers":[{"driver":{"id":4},"laps":[{"number":2,"time":33500}]}]}"#
        let nextFrame = stream.apply(delta, now: now)
        let next = try #require(nextFrame)
        #expect(next.drivers.first?.bestLap == 33012)
        links.update(primary: primary, secondary: next, track: .premium)
        #expect(links.count == 0)
        #expect(stream.apply(#"{"id":10}"#, now: now)?.drivers.isEmpty == true)
        #expect(stream.apply(#"{"track":"premium","id":9}"#, now: now) == nil)
    }
}
