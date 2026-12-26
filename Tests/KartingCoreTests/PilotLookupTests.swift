import Foundation
import Testing
@testable import KartingCore

struct PilotLookupTests {
    private func pilot(_ id: Int, _ name: String = "Rocket", on track: RaceTrack = .premium) throws -> Pilot {
        let reference = try #require(TimingProfileReference(track: track, kind: .driver, id: id))
        return Pilot(reference: reference, name: name)
    }

    private func record(_ id: String, alias: String = "Rocket") throws -> ActivityBoxPilotRanking {
        try JSONDecoder().decode(ActivityBoxPilotRanking.self, from: Data("""
        {"position":1,"participant":"\(alias)","personId":"\(id)","kart":"7","date":"2026-12-02T18:17:00+03:00","score":"32.100"}
        """.utf8))
    }

    @Test func scopeAndVenueConstrainReads() throws {
        let a = try pilot(1), b = try pilot(2, "Other"), foreign = try pilot(1, on: .narvskaya)
        let rows = [b, a, a, foreign]
        let records = [try record("123"), try record("0", alias: "Other")]
        let grid = PilotLookup(track: .premium, start: nil, scope: .publicRace)
        let personal = PilotLookup(track: .premium, start: nil, scope: .personalRace)
        #expect(grid.targets(rows, records: records) == [a])
        #expect(personal.targets(rows, records: records) == [a, b])
        #expect(grid.scope.archiveReads < personal.scope.archiveReads)
        #expect(personal.scope.archiveReads < PilotLookup.Scope.profile.archiveReads)
        #expect(grid.targets([try pilot(5, "Unnamed")], records: [try record("1", alias: "unnamed")]).isEmpty)
        let start = try #require(records.first?.recordedAt)
        let slots = PilotLookup.precedingSlots(start)
        #expect(slots.count == 6)
        #expect(slots.last?.lowerBound == start.addingTimeInterval(-5400))
        #expect(slots.first?.upperBound == start)
    }

    @Test func ambiguousOrIncompleteEvidenceCannotConfirmAnOldNickname() throws {
        let lookup = PilotLookup(track: .premium, start: nil, scope: .profile)
        let a = try pilot(1, "New"), b = try pilot(2)
        let rank = try record("63000000000000001")
        let when = try #require(rank.recordedAt)
        let row = DriverResult(id: 1, position: "1", name: " ROCKET ", kart: "9", laps: 9, bestLap: "32.100",
                               bestLapKart: "7", profile: a.reference)
        let heat = HeatDetails(startedAt: when, drivers: [row])
        func ids(_ heats: [HeatDetails], _ records: [ActivityBoxPilotRanking]) -> [String] {
            lookup.links(for: [a, b], heats: heats, records: records).map(\.activityBox.id)
        }
        #expect(ids([heat], [rank, rank]) == ["63000000000000001"])
        #expect(ids([heat, heat], [rank]).isEmpty)
        #expect(ids([heat], [rank, try record("0")]).isEmpty)
        #expect(ids([heat], [rank, try record("999")]).isEmpty)
        var other = row
        other.profile = b.reference
        #expect(ids([HeatDetails(startedAt: when, drivers: [row, other])], [rank]).isEmpty)
        other.profile = try pilot(1, on: .narvskaya).reference
        #expect(ids([HeatDetails(startedAt: when, drivers: [other])], [rank]).isEmpty)
        other = row
        other.activityBoxPersonID = "999"
        #expect(ids([HeatDetails(startedAt: when, drivers: [other])], [rank]).isEmpty)
        let later = HeatDetails(startedAt: when.addingTimeInterval(3601), drivers: [row])
        #expect(ids([later], [rank]).isEmpty)
    }

    @Test func prioritizesSharedProtocolsAndSkipsCurrentRace() throws {
        let a = try pilot(1), b = try pilot(2)
        let date = Date(timeIntervalSince1970: 12_000)
        let lookup = PilotLookup(track: .premium, start: date, scope: .personalRace)
        func profile(_ ids: [Int]) -> TimingProfile {
            let rows = ids.map { id in
                TimingProfileResult(id: id, heat: HeatSummary(id: id, name: "", date: "", time: "", driverCount: nil),
                                    lapTime: 0, date: date.addingTimeInterval(Double(id - 3) * 600),
                                    when: "", counterpart: nil, counterpartName: nil)
            }
            return TimingProfile(name: "Pilot", lapCount: nil, heatCount: nil, results: rows)
        }
        let visits = lookup.visits([a.reference: profile([1, 2, 3]), b.reference: profile([1, 1])], records: [])
        #expect(visits.map(\.heat.id) == [1, 2])
        #expect(visits.first?.drivers == [a.reference, b.reference])
    }

    @Test func nicknameAndFullNameMustAgree() throws {
        let row = try record("123")
        let start = try #require(row.recordedAt)
        let portraits = ActivityBoxRacePortraits(track: .premium, startedAt: start, records: [row, try record("456", alias: "Pilot")])
        #expect(portraits.pilot(name: "Pilot", nickname: "Rocket", kart: "7", bestLap: 32100) == nil)
        #expect(portraits.pilot(name: "Unknown", nickname: "Rocket", kart: "7", bestLap: 32100)?.id == "123")
    }

    @Test func readsBothPublishedHintsBeforeAcceptingAnyLink() throws {
        let a = try pilot(1)
        let first = try record("123")
        let second = try JSONDecoder().decode(ActivityBoxPilotRanking.self, from: Data("""
        {"position":1,"participant":"Rocket","personId":"456","kart":"7","date":"2026-12-03T18:17:00+03:00","score":"32.100"}
        """.utf8))
        let records = [first, second]
        let lookup = PilotLookup(track: .premium, start: nil, scope: .profile)
        let kart = try #require(TimingProfileReference(track: .premium, kind: .kart, id: 7))
        let results = records.enumerated().map { index, row in
            TimingProfileResult(id: index, heat: HeatSummary(id: index + 1, name: "", date: "", time: "", driverCount: nil),
                                lapTime: 32100, date: row.recordedAt, when: "", counterpart: kart, counterpartName: "7")
        }
        let profile = TimingProfile(name: "Rocket", lapCount: nil, heatCount: nil, results: results)
        let visits = lookup.visits([a.reference: profile], records: records)
        let row = DriverResult(id: 1, position: "1", name: "Rocket", kart: "7", laps: 9, bestLap: "32.100", profile: a.reference)
        let proofs = [2: HeatDetails(startedAt: second.recordedAt, drivers: [row])]
        let step = lookup.next(for: [a], visits: visits, proofs: proofs, records: records, attempted: [2], requested: [])
        guard case .protocolPage(let visit) = step else { Issue.record("Missing second verification"); return }
        #expect(visit.heat.id == 1)
        let all = proofs.merging([1: HeatDetails(startedAt: first.recordedAt, drivers: [row])]) { a, _ in a }
        let dates = Set(records.compactMap(\.recordedAt))
        for loaded in [proofs, all] {
            let final = lookup.next(for: [a], visits: visits, proofs: loaded, records: records, attempted: [1, 2], requested: dates)
            guard case .finished(let links) = final else { Issue.record("Budget exceeded"); return }
            #expect(links.isEmpty)
        }
    }

    @Test func aSharedHeatOnlyRequestsOneRanking() throws {
        let a = try pilot(1)
        let rank = try record("123")
        let start = try #require(rank.recordedAt)
        let result = TimingProfileResult(id: 1, heat: HeatSummary(id: 1, name: "", date: "", time: "", driverCount: nil),
                                        lapTime: 0, date: start, when: "", counterpart: nil, counterpartName: nil)
        let profile = TimingProfile(name: "Rocket", lapCount: nil, heatCount: nil, results: [result])
        let lookup = PilotLookup(track: .premium, start: nil, scope: .publicRace)
        let visits = lookup.visits([a.reference: profile], records: [])
        let row = DriverResult(id: 1, position: "1", name: "Rocket", kart: "7", laps: 9, bestLap: "32.100", profile: a.reference)
        let proofs = [1: HeatDetails(startedAt: start, drivers: [row])]
        let next = lookup.next(for: [a], visits: visits, proofs: proofs, records: [], attempted: [1], requested: [])
        guard case .ranking(let requested) = next else { Issue.record("Missing ranking"); return }
        #expect(requested == start)
        let step = lookup.next(for: [a], visits: visits, proofs: proofs, records: [rank], attempted: [1], requested: [start])
        guard case .finished(let links) = step else { Issue.record("Repeated lookup"); return }
        #expect(links.map(\.activityBox.id) == ["123"])
    }
}
