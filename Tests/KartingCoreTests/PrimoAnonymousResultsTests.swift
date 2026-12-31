import Foundation
import KartingCore
import Testing

struct PrimoAnonymousResultsTests {
    private let header = #"<p class="session-sub">Track — <time datetime="2026-01-03T08:30:00.000Z"></time></p>"#
    private let unnamed = "<tr><td>1</td><td>12</td><td>&nbsp;</td><td>29.030</td><td>2</td><td>9.400</td></tr>"
    private let named = "<tr><td>2</td><td>7</td><td>Blue</td><td>30.001</td><td>1</td><td>9.600</td></tr>"
    private let first = #"{"kart_no":"12","driver":null,"position":1,"laps":1,"last_lap":"30.102","s2":"9.007"}"#
    private let second = #"{"kart_no":"12","laps":2,"last_lap":"29.030","s5":"5.900"}"#
    private let other = #"{"kart_no":"7","driver":"Blue","laps":1,"last_lap":"30.001"}"#

    private func table(_ rows: String) -> String {
        """
        <div><table><tr><th>Pos.</th><th>Kart</th><th>Driver</th><th>Best lap</th><th>Laps</th><th>S1</th></tr>
        \(rows)</table></div>
        """
    }

    private func results(_ rows: String, _ frames: [String]) throws -> HeatDetails {
        let body = frames.map { #"{"rows":[\#($0)]}"# }.joined(separator: ",")
        let html = "<h1>Race</h1>" + header + "<h2>Final classification</h2>" + table(rows)
        return try PrimoArchiveParser.results(html, id: 18, replay: Data(#"{"frames":[\#(body)]}"#.utf8))
    }

    @Test func historyCountsKartsButDoesNotInventPilotIdentities() throws {
        let invalid = ["", "—", "0", "-1", "unknown"].map { unnamed.replacingOccurrences(of: ">12<", with: ">\($0)<") }.joined()
        let html = #"<h3><a href="/en/results/primo-karting/18">Race</a></h3>"# + header + table(unnamed + named + invalid)
        let session = try #require(PrimoArchiveParser.parseSessions(html).first)
        #expect(session.heat.driverCount == 2)
        #expect(session.drivers.compactMap(\.publishedName) == ["Blue"])
        #expect(PrimoArchiveIdentity(session).rows.map(\.name) == ["Blue"])
        let kart = try #require(session.drivers.first)
        #expect(kart.name.isEmpty && kart.profile == nil && kart.kartProfile?.id == 12)
        #expect(PilotRaceMatch.Finish(kart) == nil)
        let rankings = PrimoArchiveParser.kartRankings([session])
        #expect(rankings.map(\.bestLap).sorted() == [29030, 30001])
        let run = try #require(rankings.first { $0.id.id == 12 }?.sample?.results.first)
        #expect(run.counterpart == nil && run.counterpartName == nil)
        #expect(rankings.first { $0.id.id == 7 }?.sample?.results.first?.counterpartName == "Blue")
    }

    @Test func anonymousAndNamedRowsHaveSeparateLapHistories() throws {
        let heat = try results(unnamed + named, [first + "," + other, other + "," + first, second])
        let kart = try #require(heat.fastestDriver)
        #expect(kart.publishedName == nil && kart.kart == "12" && kart.position == "1")
        #expect(kart.laps == 2 && kart.bestLapNumber == 2 && !heat.lapDataUnavailable)
        #expect(kart.lapResults.compactMap(\.time) == [30102, 29030])
        #expect(kart.lapResults.first?.sectors == [nil, 9007, nil])
        #expect(kart.lapResults.last?.sectors == [nil, nil, nil, nil, 5900])
        #expect(kart.lapResults.first?.position == "1" && kart.facts.first?.value == "9.400")
        #expect(heat.drivers.last?.publishedName == "Blue")
        #expect(heat.drivers.last?.lapResults.compactMap(\.time) == [30001])
        let again = try results(unnamed, [first])
        #expect(again.fastestDriver?.bestLap == "29.030" && again.fastestDriver?.bestLapNumber == nil)
    }

    @Test func repeatedKartInClassificationRequiresAnExactNamedMatch() throws {
        let duplicate = try results(unnamed + unnamed, [first])
        #expect(duplicate.drivers.count == 2 && duplicate.lapDataUnavailable)
        let mixed = try results(unnamed + named.replacingOccurrences(of: ">7<", with: ">12<"),
                                [first, other.replacingOccurrences(of: #""7""#, with: #""12""#)])
        #expect(mixed.drivers.first?.lapResults.isEmpty == true)
        #expect(mixed.drivers.last?.lapResults.first?.time == 30001)
    }

    @Test func identicalLapSequenceCannotIdentifyAnAnonymousKart() throws {
        let laps = [30102, 29030, 29100, 30051].enumerated().map {
            LapResult(id: $0.offset + 1, number: $0.offset + 1, time: $0.element)
        }
        let known = DriverResult(id: 1, position: "1", name: "Blue", kart: "12", laps: 4, bestLap: "29.030", lapResults: laps)
        let finish = try #require(PilotRaceMatch.Finish(known))
        var heat = try results(unnamed, [])
        heat.drivers[0].lapResults = laps
        #expect(finish.matchesLaps(known))
        #expect(!finish.matchesLaps(heat.drivers[0]))
        #expect(PilotRaceMatch.winner(in: heat, named: "") == nil)
    }

    @Test func conflictingReplayInvalidatesOnlyThatKartIncludingEarlierLaps() throws {
        for conflict in [
            second + "," + second,
            #"{"kart_no":"12","driver":"Red"}"#,
            #"{"kart_no":"12","laps":0}"#,
            #"{"kart_no":"12","laps":1,"last_lap":"28.500"}"#
        ] {
            let heat = try results(unnamed + named, [first, conflict, second + "," + other])
            #expect(heat.drivers.first?.lapResults.isEmpty == true)
            #expect(heat.drivers.first?.bestLap == "29.030")
            #expect(heat.drivers.last?.lapResults.first?.time == 30001)
        }
    }

    @Test func emptyReplayAndPlaceholdersPreserveOfficialStandings() throws {
        for placeholder in ["", " ", "-", "–", "—"] {
            let row = unnamed.replacingOccurrences(of: "&nbsp;", with: placeholder)
            let heat = try results(row, [])
            #expect(heat.fastestDriver?.publishedName == nil && heat.fastestDriver?.bestLap == "29.030")
            #expect(heat.lapDataUnavailable)
            let replay = first.replacingOccurrences(of: "null", with: "\"\(placeholder)\"")
            let available = try results(row, [replay])
            #expect(available.drivers.first?.lapResults.first?.time == 30102)
        }
    }
}
