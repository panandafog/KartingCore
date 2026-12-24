import Foundation
import KartingCore
import Testing

struct PrimoTests {
    private let header = #"<p class="session-sub">Track — <time datetime="2026-01-03T08:30:00.000Z"></time></p>"#
    private let row = "<tr><td>A</td><td>12</td><td>29.030</td></tr>"

    private func table(_ rows: String) -> String {
        "<div><table><tr><th>Driver</th><th>Kart</th><th>Best lap</th></tr>\(rows)</table></div>"
    }

    @Test func historyUsesMoscowTimeAndExcludesTheBoundaryHeat() throws {
        let html = #"<h3><a href="/en/results/primo-karting/18">Race</a></h3>"# + header + table(row)
        let page = try PrimoArchiveParser.history(html, before: nil)
        let heat = try #require(page.days.first?.heats.first)
        #expect(heat.id == 18)
        #expect(heat.time == "11:30")
        #expect(heat.source == .kartCenterArchive)
        let cursor = try #require(page.nextCursor)
        let next = try PrimoArchiveParser.history(html, before: cursor)
        #expect(next.days.isEmpty)
        #expect(next.nextCursor == nil)
        let sessions = try PrimoArchiveParser.sessions(html, before: nil)
        let kart = try #require(PrimoArchiveParser.kartRankings(sessions + sessions).first)
        #expect(kart.sample?.heatCount == 1)
        #expect(kart.sample?.averageLap == 29030)
    }

    @Test func replayKeepsSectorsAndNeverDistributesAmbiguousLaps() throws {
        let frame = #"{"rows":[{"driver":"A","kart_no":"12","laps":2,"last_lap":"29.030","s1":"9.210","s3":"9.480"}]}"#
        let replay = Data(#"{"frames":[\#(frame),\#(frame)]}"#.utf8)
        let prefix = "<h1>Race</h1>" + header + "<h2>Final classification</h2>"
        let otherKart = row.replacingOccurrences(of: ">12<", with: ">13<")
        let heat = try PrimoArchiveParser.results(prefix + table(row + otherKart), id: 18, replay: replay)
        #expect(heat.drivers.count == 2)
        #expect(heat.drivers.first?.bestLapNumber == 2)
        #expect(heat.drivers.first?.lapResults.count == 1)
        #expect(heat.drivers.first?.lapResults.first?.sectors == [9210, nil, 9480])
        #expect(heat.drivers.last?.lapResults.isEmpty == true)
        let ambiguous = try PrimoArchiveParser.results(prefix + table(row + row), id: 18, replay: replay)
        #expect(ambiguous.lapDataUnavailable)
        let missing = try PrimoArchiveParser.results(prefix + table(row), id: 18, replay: Data("offline".utf8))
        #expect(missing.lapDataUnavailable)
        #expect(missing.drivers.first?.bestLap == "29.030")
    }

    @Test func finalSectorsStaySeparateFromSparseReplaySectors() throws {
        let html = "<h1>Race</h1>" + header + """
        <h2>Final classification</h2><div><table>
        <tr><th>Driver</th><th>Kart</th><th>Best lap</th><th>S5</th><th>S4</th></tr>
        <tr><td>A</td><td>12</td><td>29.030</td><td>5.710</td><td>6.021</td></tr></table></div>
        """
        let replay = #"{"frames":[{"rows":[{"driver":"A","kart_no":"12","laps":2,"last_lap":"29.030","s5":"5.900"}]}]}"#
        let heat = try PrimoArchiveParser.results(html, id: 18, replay: Data(replay.utf8))
        let driver = try #require(heat.drivers.first)
        #expect(driver.facts.map(\.label) == ["S4", "S5"])
        #expect(driver.facts.map(\.value) == ["6.021", "5.710"])
        #expect(driver.lapResults.first?.sectors == [nil, nil, nil, nil, 5900])
    }

    @Test func recordGroupsPreserveSourceAndCategory() throws {
        let widget = """
        <section class="slide"><h2>Monthly</h2><span class="kart_chip">KID</span>
        <li class="result"><span class="result_name">A &amp; B</span><span class="result_rank">1</span>
        <span class="result_value">25.015</span></li></section>
        """
        let group = try #require(PrimoRecordsParser.parseWidget(widget).first)
        #expect(group.source == .apexRecords)
        #expect(group.subtitle == "KID")
        #expect(group.records.first?.name == "A & B")
        #expect(group.records.first?.lapTime == 25015)
        let html = #"<section class="records-sec"><tr><td>1</td><td>22.512</td><td>A</td></tr></section>"#
        let archive = try #require(PrimoRecordsParser.parseHallOfFame(html))
        #expect(archive.source == .kartCenterArchive)
        #expect(archive.records.first?.lapTime == 22512)
    }

    @Test func pollingResetClearsDriverCellsAndCursor() throws {
        var client = ApexLivePolling()
        var state = ApexLiveState()
        let grid = """
        1@42@init|r
        grid||<tr><th data-type="lap">Laps</th></tr><tr data-id="r9" data-pos="1"><td data-id="l">2</td></tr>
        """
        let message = try #require(try client.payload(from: grid))
        #expect(state.apply(message, receivedAt: .now)?.drivers.count == 1)
        #expect(client.nextURL(at: .now).absoluteString.contains("index=42"))
        let reset = try #require(try client.payload(from: "1@42@REFRESH_BROWSER"))
        #expect(state.apply(reset, receivedAt: .now)?.drivers.isEmpty == true)
        #expect(state.apply("l||3", receivedAt: .now) == nil)
        #expect(client.nextURL(at: .now).absoluteString.contains("index=0"))
    }
}
