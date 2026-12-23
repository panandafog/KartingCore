import Foundation
import KartingCore
import Testing

struct ClubLocationTests {
    @Test func mapServicesUseTheSameDestinationInTheirOwnCoordinateOrder() throws {
        var sites = Set<URL>()
        for track in RaceTrack.allCases {
            #expect(track.clubWebsite.scheme == "https")
            #expect(sites.insert(track.clubWebsite).inserted)
            let lngLat = track.twoGISDirections.lastPathComponent.split(separator: ",")
            try #require(lngLat.count == 2)
            let destination = lngLat.reversed().joined(separator: ",")
            #expect(destination.hasPrefix("59.") || destination.hasPrefix("60."))
            func param(_ url: URL, _ key: String) -> String? {
                URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == key }?.value
            }
            #expect(param(track.googleDirections, "destination") == destination)
            #expect(param(track.yandexDirections, "rtext") == "~" + destination)
        }
    }

    @Test func dailyHoursIgnoreOtherDashboardItems() throws {
        let data = Data(#"[{"kind":6,"data":1},{"kind":3,"data":{"closed":"Closed","days":[{"day":"Mon","isCurrent":true}]}}]"#.utf8)
        let items = try JSONDecoder().decode([ClubDashboardItem].self, from: data)
        let schedule = try #require(items.compactMap(\.schedule).first)
        #expect(schedule.days.first?.isCurrent == true)
        #expect(schedule.closed == "Closed")
        #expect(schedule.days.first?.value == nil)
    }
}
