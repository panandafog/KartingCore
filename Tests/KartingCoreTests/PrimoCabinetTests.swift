import Foundation
import KartingCore
import Testing

struct PrimoCabinetTests {
    @Test func selectionCarriesDatesAndWeightsAndSearchOnlyOnFirstPage() throws {
        let config = try PrimoCabinet.parseRanking("""
        var results_config = {
        member_log_id: 123,
        count: 20,
        challenge_id: 7
        };
        <div id="filter_kart"><li data-value="0">All</li><li data-value="5" disabled>Offline</li></div>
        <div id="filter_gender"><li data-value="1;80">Category</li></div>
        <div id="filter_period"><li data-value="0">All</li><li data-value="9" data-parent_group="9">Month</li>
        <li data-value="9;2026-01-01;2026-02-01" data-selected="1">January</li></div>
        """)
        #expect(config.kart.options.count == 1)
        #expect(config.period.options.last?.group == "Month")
        var selection = PrimoCabinet.Selection(config)
        selection.search = "Pilot"
        let first = PrimoCabinet.fields(selection, start: 1, config: config)
        #expect(first["search"] == "Pilot")
        #expect(first["period_start"] == "2026-01-01")
        #expect(first["period_end"] == "2026-02-01")
        #expect(first["weight"] == "80")
        let next = PrimoCabinet.fields(selection, start: 21, config: config)
        #expect(next["search"] == "")
        #expect(next["start"] == "21")
    }

    @Test func publishedProfileRequiresMatchingClubAndRowIdentifier() throws {
        let row = #"data-member_id="12" onclick="location.href='member.php?center=51&amp;member=12'""#
        #expect(PrimoCabinet.linkedMemberID(in: row) == "12")
        #expect(PrimoCabinet.linkedMemberID(in: row.replacingOccurrences(of: "center=51", with: "center=5")) == nil)
        #expect(PrimoCabinet.linkedMemberID(in: row.replacingOccurrences(of: "member=12", with: "member=4")) == nil)
        #expect(!PrimoCabinet.isCabinetURL(URL(string: "https://example.org/gokarts/member.php")!))
    }

    @Test func rejectsUnexpectedProfileAndIgnoresInvalidLaps() throws {
        let html = """
        var member_config = {
        member_id: "7",
        own_profile: true,
        last_race: {"laps":[[2,31010],[1,29000],[1,29000],[3,0]],"best_time_millisecond":29000}
        };
        """
        #expect(throws: PrimoCabinetError.format) { try PrimoCabinet.parseMemberProfile(html, memberID: "8") }
        let profile = try PrimoCabinet.parseMemberProfile(html, memberID: "7")
        #expect(profile.lastLaps.map(\.milliseconds) == [29000, 31010])
        #expect(profile.lastBestLap == 29000)
    }

    @Test func distinguishesSignOutFromDamagedResponses() throws {
        #expect(throws: PrimoCabinetError.expired) {
            try PrimoCabinet.parseRanking("var results_config = {\nmember_log_id: 0,\ncount: 20\n};")
        }
        #expect(throws: PrimoCabinetError.format) { try PrimoCabinet.parseRanking("<html></html>") }
        #expect(throws: PrimoCabinetError.format) { try PrimoCabinet.checkLogin("<!doctype html>") }
        #expect(throws: PrimoCabinetError.credentials) { try PrimoCabinet.checkLogin("rejected") }
    }

    @Test func maintenancePagesAndGatewayFailuresDoNotRejectSavedCredentials() throws {
        for reply in [
            "<h1>Service Unavailable</h1>", "\u{FEFF}<!DOCTYPE html>", #"{ "status": 503 }"#,
            "HTTP/1.1 502 Bad Gateway", "503 Service Temporarily Unavailable", "Gateway Timeout",
            "Too Many Requests", "Internal Server Error", "429", "  bad gateway\n"
        ] {
            #expect(throws: PrimoCabinetError.format) { try PrimoCabinet.checkLogin(reply) }
        }
        #expect(throws: PrimoCabinetError.expired) { try PrimoCabinet.checkLogin("not_log") }
        #expect(throws: PrimoCabinetError.credentials) { try PrimoCabinet.checkLogin("rejected") }
        try PrimoCabinet.checkLogin("\u{FEFF}ok\n")
    }
}
