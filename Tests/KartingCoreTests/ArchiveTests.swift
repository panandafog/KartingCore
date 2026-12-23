import Foundation
import KartingCore
import Testing

struct ArchiveTests {
    @Test func referencesCannotCrossClubs() throws {
        let reference = try #require(TimingProfileReference(track: .revo, kind: .driver, id: 7))
        let html = """
        <h2>A</h2><b>Laps:</b> 7 <b>Heats:</b> 2
        <table><tbody><tr><td><a href="/tracks/revo/heats/2">Race</a></td><td>12</td><td>33.200</td><td>Dec 1, 12:00</td></tr>
        <tr><td><a href="/tracks/drive/heats/1">Race</a></td><td>1</td><td>32.022</td><td>Dec 1, 12:03</td></tr></tbody></table>
        """
        let profile = try TimingProfileParser.parse(html, reference: reference)
        #expect(profile.results.map(\.heat.id) == [2])
        #expect(profile.bestLap == 33200)
        #expect(profile.heatCount == 2 && profile.lapCount == 7)
    }

    @Test func preserveSourceAndProfileIDs() throws {
        let url = TimingArchiveParser.archiveURL(for: .drive).appending(path: "42")
        let data = Data(#"{"id":42,"drivers":[{"id":9,"name":"A","kart_id":6,"laps":[{"number":1,"time":37103}]}]}"#.utf8)
        let result = try TimingArchiveParser.parseResults(data, url: url)
        let driver = try #require(result.drivers.first)
        #expect(driver.profile == TimingProfileReference(track: .drive, kind: .driver, id: 9))
        #expect(driver.kartProfile == TimingProfileReference(track: .drive, kind: .kart, id: 6))
        #expect(driver.bestLap == "37.103")
        #expect(throws: ArchiveError.self) {
            try TimingArchiveParser.parseResults(data, url: url.deletingLastPathComponent().appending(path: "99"))
        }
    }

    @Test func keepKartChronoSeparateFromPublicArchive() throws {
        let html = """
        <div class="archiveDateHeader">23.12.2026</div>
        <a href="?runId=8"><div id="archiveRunName"><div>Final</div></div><div id="archiveRunStart">12:30</div></a>
        """
        let heat = try #require(KartChronoParser.parseHistory(html).first?.heats.first)
        #expect(heat.source == .kartChronoArchive)
        #expect(heat.id == 8)
        #expect(KartChronoParser.decodeLaps("AQID").isEmpty)
    }

    @Test func rankPilotsByScopedID() throws {
        let url = TimingProfileParser.rankingURL(for: .init(track: .premium, period: .day), kind: .driver)
        let rows = [1, 2, 1].map {
            "<tr><td>1</td><td><a href=\"/tracks/premium/drivers/\($0)\">A</a></td><td>4</td><td>1:04.001</td><td></td><td></td></tr>"
        }
        let ranks = try TimingProfileParser.parsePilotRankings("<tbody>" + rows.joined() + "</tbody>", url: url)
        #expect(ranks.map(\.id.id) == [1, 2])
        #expect(ranks.first?.bestLap == 64001)
    }

    @Test func runningAveragesFollowChronologicalOrder() {
        let points = [33001, 34000, 32002].enumerated().map {
            LapTrendPoint(id: String($0.offset), title: "", date: Date(timeIntervalSince1970: Double($0.offset)), milliseconds: $0.element)
        }
        #expect(LapTrend(points: points.reversed()).runningAverages.map(\.milliseconds) == [33501, 33001])
    }
}
