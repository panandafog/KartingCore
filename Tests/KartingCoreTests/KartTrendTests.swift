import Foundation
@testable import KartingCore
import Testing

struct KartTrendTests {
    typealias Pace = KartPaceAdjustment
    let now = ArchiveTime.date("2026-12-27", format: "yyyy-MM-dd")!.addingTimeInterval(8000)

    // Each driver tries kart 1 before the same three opponents. Shared races contain different drivers.
    private func races(delta: Int = -300, recentCount: Int = 6, reverse: Bool = false,
                       newLayout: Bool = false, newSource: Bool = false, weather: Int = 0) -> [Pace.Sample] {
        var rows = [Pace.Sample]()
        let today = ArchiveTime.date("2026-12-27", format: "yyyy-MM-dd")!
        for day in [6, 5, 3, 2] {
            let recent = day <= 3
            for i in 0..<(recent ? recentCount : 6) {
                for kart in 1...4 {
                    let slot = (recent && reverse ? 5 - kart : kart) + i
                    let date = today.addingTimeInterval(Double(slot * 1200 - day * 86400))
                    let ms = 30000 + (recent ? weather + (kart == 1 ? delta : 0) : 0)
                    rows.append(.init(kart: String(kart), driver: .activityBox("p\(i)"),
                                      source: recent && newSource ? .activityBoxLive : .activityBoxSaved,
                                      date: date, configuration: recent && newLayout ? "B" : "A",
                                      heatID: "\(slot)", time: ms))
                }
            }
        }
        return rows
    }

    private func trend(_ rows: [Pace.Sample]) -> Pace.Trend? {
        Pace.trends(samples: rows, period: .week, now: now)["1"]
    }

    @Test func detectsRelativeChangeAndDeduplicatesDriversAndSharedHeats() throws {
        let rows = races()
        let result = try #require(trend(rows + rows.reversed()))
        let change = try #require(result.change)
        #expect(result.daysPerWindow == 3)
        #expect(result.peers.map(\.kart) == ["2", "3", "4"])
        #expect(result.peers.map(\.heats) == [20, 16, 12])
        #expect(change.percent == -1 && change.agreeing == 3 && change.opponents == 3)
        #expect(change.earlierDrivers == 6 && change.recentDrivers == 6)
        #expect(trend(races(delta: 600))?.change?.percent == 2)
        #expect(trend(races(delta: 0, weather: 3000))?.change?.percent == 0)
    }

    @Test func missingEvidenceIsNotAZeroChange() {
        #expect(trend(races(recentCount: 4))?.change == nil)
        #expect(trend(races(reverse: true))?.change == nil)
        #expect(trend(races(newLayout: true))?.change == nil)
        #expect(trend(races(newSource: true))?.change == nil)
        #expect(trend(races(delta: -10000))?.change == nil)
        #expect(trend(races().filter { $0.kart != "4" })?.change == nil)
        #expect(Pace.trends(samples: races(), period: .day, now: now).isEmpty)
    }

    @Test func currentDayAndPartialOldestDayAreExcluded() throws {
        let start = try #require(ArchiveTime.date("2026-12-27", format: "yyyy-MM-dd"))
        #expect(now >= start && now < start.addingTimeInterval(86400))
        let rows = races()
        let partial = rows.filter { $0.date < start.addingTimeInterval(-5 * 86400) }
        #expect(trend(partial) == nil)
        let shifted = rows.map {
            Pace.Sample(kart: $0.kart, driver: $0.driver, source: $0.source,
                        date: $0.date.addingTimeInterval(-86400), configuration: $0.configuration,
                        heatID: $0.heatID, time: $0.time)
        }
        // Only one completed day now remains before the midpoint.
        #expect(trend(shifted)?.change == nil)
        let future = rows.map {
            Pace.Sample(kart: $0.kart, driver: $0.driver, source: $0.source,
                        date: $0.date.addingTimeInterval(2 * 86400), configuration: $0.configuration,
                        heatID: $0.heatID, time: $0.time)
        }
        #expect(trend(future)?.change == nil)
    }

    @Test func duplicatedHeatsCannotCreatePeersAndUnmatchedOrdersDoNotCount() {
        let rows = races()
        let few = rows.filter { $0.heatID == "4" && $0.date > now.addingTimeInterval(-4 * 86400) }
        #expect(trend(few + few + few) == nil)
        let unordered = rows.map {
            Pace.Sample(kart: $0.kart, driver: $0.driver, source: $0.source,
                        date: Date(timeIntervalSince1970: floor(($0.date.timeIntervalSince1970 + 10800) / 86400) * 86400),
                        configuration: $0.configuration, heatID: $0.heatID, time: $0.time)
        }
        #expect(trend(unordered)?.peers.count == 3)
        #expect(trend(unordered)?.change == nil)
    }
}
