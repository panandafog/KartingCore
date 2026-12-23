import Foundation
import KartingCore
import Testing

struct PrimoMobileTests {
    @Test func mobileDatesIncludeEnglishMonthNamesAndMoscowTime() throws {
        let expected = try Date("2026-12-07T17:15:00Z", strategy: .iso8601)
        #expect(PrimoCabinet.progressDate("Dec. 7, 2026 20:15") == expected)
        #expect(PrimoCabinet.progressDate("07/12/2026 20:15") == expected)
        #expect(PrimoCabinet.progressDate("2026-12-07 20:15:00") == expected)
        #expect(PrimoCabinet.progressDate("unknown") == nil)
    }

    @Test func progressSeparatesCategoriesAndDropsDuplicateSessionsWithinEach() throws {
        let response = """
        <div class="kart"><ul><li data-id="7">Junior</li></ul></div>
        var graphic_data = {"1":{"7":[{"time_millisecond":"30001","session_id":"88","date":"Dec. 7, 2026 20:15"},
            {"time_millisecond":30001,"session_id":"88"},{"time_millisecond":0,"session_id":"89"}],
            "10":[{"time_millisecond":30222,"session_id":"88"}]}};
        """
        let series = try PrimoCabinet.parseMobileProgress(response)
        #expect(series.map(\.kartID) == ["7", "10"])
        #expect(series.first?.kartName == "Junior")
        #expect(series.map(\.points.count) == [1, 1])
        #expect(series.first?.points.first?.startedAt != nil)
        #expect(series.last?.points.first?.startedAt == nil)
    }

    @Test func lapRequestsStayWithOneParticipant() throws {
        let roster = PrimoCabinet.parsePersonalLapDrivers("""
        <div class='row' data-member='18' data-result='991'><div class="name">Racer</div></div>
        <div class="row" data-member="0" data-result="992"><div class="name">Racer</div></div>
        <div class="row" data-member="-1"><div class="name">Unknown</div></div>
        """)
        try #require(roster.count == 3)
        let first = PrimoCabinet.lapRequests(sessionID: "12", driver: roster[0])
        #expect(first.map { $0["result_id"] } == ["991", ""])
        #expect(first.map { $0["member_id"] } == ["", "18"])
        #expect(PrimoCabinet.lapRequests(sessionID: "12", driver: roster[1]).count == 1)
        #expect(PrimoCabinet.lapRequests(sessionID: "12", driver: roster[2]).isEmpty)
    }

    @Test func missingTimeDoesNotEraseSectorSplits() throws {
        let laps = try PrimoCabinet.parsePersonalLaps("""
        [{"lap":4,"sector_5_millisecond":7200},{"lap":2,"time_millisecond":31450},{"lap":2,"time_millisecond":0}]
        """)
        #expect(laps.map(\.number) == [2, 4])
        #expect(laps.first?.time == 31450)
        #expect(laps.last?.time == nil)
        #expect(laps.last?.sectors == [nil, nil, nil, nil, 7200])
    }
}
