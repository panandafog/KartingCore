import Foundation
import Testing
@testable import KartingCore

struct PrimoIdentityTests {
    private func archive(_ id: Int = 1) throws -> PrimoArchiveIdentity {
        let html = """
        <h3><a href="/en/results/primo-karting/\(id)">Race</a></h3>
        <p class="session-sub">Track — <time datetime="2026-12-07T16:10:00.000Z"></time></p>
        <div><table><tr><th>Pos.</th><th>Driver</th><th>Kart</th><th>Best lap</th></tr>
        <tr><td>1</td><td>Blue</td><td>4</td><td>30.001</td></tr>
        <tr><td>2</td><td>Red</td><td>7</td><td>30.080</td></tr></table></div>
        """
        return PrimoArchiveIdentity(try #require(PrimoArchiveParser.sessions(html, before: nil).first))
    }

    @Test func shortlistSurvivesClockAndClassRankDifferences() throws {
        let race = try archive()
        func run(_ id: String, delta: Double = 3900) -> PrimoProgressSeries.Point {
            .init(id: id, startedAt: Date(timeIntervalSince1970: Double(race.start) + delta),
                  date: nil, race: nil, rank: "2", milliseconds: 30001)
        }
        let match = PrimoArchiveIdentity.candidates
        #expect(match([race], "blue", [run("83")]) == [1: "83"])
        #expect(match([race], "red", [run("83")]).isEmpty)
        #expect(match([race], "blue", [run("83", delta: 86400)]).isEmpty)
        #expect(match([race], "blue", [run("83"), run("84")]).isEmpty)
        let other = try archive(2)
        #expect(match([race, other], "blue", [run("83")]).isEmpty)
    }

    @Test func linksRequireOwnerAndCorroboratingFinish() throws {
        let race = try archive()
        let mine = PrimoPersonalStanding(rank: "1", name: "BLUE", kart: "4", bestLap: "30.001", isMe: true, linkedMemberID: "8")
        func other(_ id: String?, kart: String = "7", best: String = "30.080") -> PrimoPersonalStanding {
            .init(rank: "2", name: "Red", kart: kart, bestLap: best, isMe: false, linkedMemberID: id)
        }
        #expect(race.members(owner: "8", standings: [mine, other("9")]) == ["1": "8", "2": "9"])
        #expect(race.members(owner: "8", standings: [mine, other(nil)]) == ["1": "8"])
        #expect(race.members(owner: "9", standings: [mine, other("9")]).isEmpty)
        #expect(race.members(owner: "8", standings: [mine, other("8")]).isEmpty)
        #expect(race.members(owner: "8", standings: [mine, other("9", kart: "8")]).isEmpty)
        #expect(race.members(owner: "8", standings: [mine, other("9", best: "30.081")]).isEmpty)
    }

    @Test func profileRequiresMoreThanNickname() throws {
        let row = try archive().rows[0]
        func profile(_ name: String, _ best: Int) -> PrimoMemberProfile {
            .init(nickname: name, portrait: nil, skill: nil, skillPoints: nil, distance: nil, lapCount: nil,
                  sessions: nil, races: nil, lastRank: "1", lastBestLap: best, lastLaps: [], historyPageSize: nil)
        }
        #expect(row.confirmed(by: profile("blue", 30001), laps: []))
        #expect(!row.confirmed(by: profile("blue", 30002), laps: []))
        #expect(!row.confirmed(by: profile("red", 30001), laps: []))
    }
}
