import Foundation
import KartingCore
import Testing

struct AnalyticsTests {
    @Test func paceRejectsInvalidLapsAndPreservesRosterIndices() throws {
        func driver(_ id: Int, _ times: [Int]) -> DriverResult {
            var laps = times.enumerated().map { LapResult(id: $0.offset, number: $0.offset + 1, time: $0.element) }
            laps += [LapResult(id: 10, number: 11, time: 100, isPaceLap: false),
                     LapResult(id: 11, number: 12, time: 200, countsForRace: false)]
            return DriverResult(id: id, position: nil, name: "Driver", kart: nil, laps: nil, bestLap: nil, lapResults: laps)
        }
        let rows = RacePace.comparison([driver(7, [31_000, 32_000]), driver(8, [30_000, 0]), driver(9, [30_000, 30_500, 30_701])])
        #expect(rows.map(\.index) == [2, 0])
        #expect(rows.map(\.gap) == [0, 1000])
        let first = try #require(rows.first?.pace)
        #expect(first.nearBest == 2 && first.count == 3 && first.bestThree == 30_400)
        #expect(rows.last?.pace.bestThree == nil)
    }

    @Test func progressUsesMoscowDaysAndValidResults() throws {
        let start = try #require(ActivityBoxDate.parse("2026-03-01T21:00:00Z"))
        let dates = [start.addingTimeInterval(-1), start, start.addingTimeInterval(60)]
        let stats = PersonalRaceStats(positions: [0, 1, 3, 5], times: [0, 31_000, 30_001], dates: dates)
        #expect(stats.dates.count == 2 && stats.average == 3 && stats.wins == 1 && stats.podiums == 2)
        #expect(stats.laps?.mean == 30_501 && stats.best == 30_001 && stats.laps?.count == 2)
        let filter = ProgressFilter(period: .day)
        let interval = filter.interval(in: filter.period.intervals(for: dates))
        #expect(dates.filter { filter.includes($0, in: interval) }.count == 2)
        #expect(LapSummary([0, -1]) == nil)
    }

    @Test func adjustmentKeepsFleetsAndClubsSeparate() {
        let day = Date(timeIntervalSince1970: 3600)
        func sample(_ kart: String, _ id: Int, _ time: Int, _ track: RaceTrack = .premium,
                    configuration: String = "A") -> KartPaceAdjustment.Sample {
            .init(kart: kart, driver: .archive(TimingProfileReference(track: track, kind: .driver, id: id)!),
                  source: .publicArchive, date: day, configuration: configuration, heatID: kart, time: time)
        }
        let runs = [sample("1", 1, 30000), sample("1", 1, 40000), sample("2", 1, 29000),
                    sample("3", 2, 27000), sample("4", 2, 28000), sample("5", 1, 23000, configuration: "B")]
        let scores = KartPaceAdjustment.scores(samples: runs)
        #expect(scores["1"]?.percent == 1.7 && scores["2"]?.percent == -1.7)
        #expect(scores["1"]?.comparisons == 1 && scores["5"] == nil)
        #expect(scores["1"]?.group != scores["3"]?.group)
        #expect(KartPaceAdjustment.scores(samples: runs + [sample("2", 1, 29000, .revo)]).isEmpty)
    }
}
