import Foundation
import KartingCore
import Testing

struct KartBenchmarkTests {
    typealias Pace = KartPaceAdjustment

    private func lap(_ time: Int, _ driver: String, _ day: Int, _ heat: String,
                     kart: String = "7", layout: String? = "A", source: DataSource = .activityBoxSaved,
                     minute: Int = 0) -> Pace.Sample {
        .init(kart: kart, driver: .activityBox(driver), source: source,
              date: Date(timeIntervalSince1970: Double(day * 86_400 + minute * 60)), configuration: layout,
              heatID: heat, time: time)
    }

    @Test func oneVoteForEachDriverAndEachActiveDay() throws {
        let samples = [
            lap(20_000, "a", 0, "h"), lap(20_100, " a ", 0, "h"), lap(20_050, "a", 0, "i"),
            lap(30_100, "b", 0, "j"), lap(31_000, "a", 1, "h"), lap(31_501, "c", 2, "h"),
            lap(31_302, "d", 3, "h"), lap(31_303, "e", 3, "i")
        ]
        let row = try #require(Pace.benchmarks(samples: samples + samples.reversed())["7"]?.first)
        #expect(row.fastestMS == 20_000 && row.secondDriverMS == 30_100)
        #expect(row.drivers == 5 && row.threeDriverMS == 31_302)
        #expect(row.days == 4 && row.medianDailyBestMS == 31_151)
        let tied = try #require(Pace.benchmarks(samples: samples + [lap(20_000, "f", 0, "k")])["7"]?.first)
        #expect(tied.secondDriverMS == 20_000 && tied.threeDriverMS == 30_100)
    }

    @Test func sparseDataDoesNotCreateAdditionalBenchmarks() throws {
        let before = lap(31_002, "p", 0, "h", minute: -181)
        let after = lap(31_001, "p", 0, "i", minute: -180)
        let two = try #require(Pace.benchmarks(samples: [before, after])["7"]?.first)
        #expect(two.days == 2 && two.drivers == 1)
        #expect(two.medianDailyBestMS == nil && two.secondDriverMS == nil && two.threeDriverMS == nil)
        let three = try #require(Pace.benchmarks(samples: [before, after, lap(29_998, "p", 2, "k")])["7"]?.first)
        #expect(three.days == 3 && three.medianDailyBestMS == 31_001 && three.threeDriverMS == nil)
        let oneDay = [lap(28_500, "p", 0, "a"), lap(30_100, "q", 0, "b"), lap(30_200, "r", 0, "c")]
        let row = try #require(Pace.benchmarks(samples: oneDay)["7"]?.first)
        #expect(row.days == 1 && row.threeDriverMS == 30_200 && row.medianDailyBestMS == nil)
    }

    @Test func insightPlotUsesOnlyActiveMoscowDaysAndKeepsTheOriginalTimes() throws {
        let rows = [lap(30_600, "x", 0, "a", minute: -181), lap(30_200, "x", 0, "b", minute: -180),
                    lap(30_400, "y", 0, "c"), lap(29_800, "y", 3, "d")]
        let info = try #require(Pace.insights(samples: rows.reversed())["7"]?.first)
        #expect(info.benchmark.dailyBests.map(\.timeMS) == [30_600, 30_200, 29_800])
        #expect(info.benchmark.dailyBests.map { $0.day.timeIntervalSince1970 } == [-97_200, -10_800, 248_400])
        #expect(info.benchmark.threeDriverMS == nil && info.benchmark.medianDailyBestMS == 30_200)
        #expect(Pace.insights(samples: Array(rows[1...2])).isEmpty)
    }

    @Test func conflictingAssignmentsDoNotDiscardUnrelatedKarts() throws {
        let rows = [lap(22_000, "p", 0, "a"), lap(23_000, "p", 0, "a", kart: "8"),
                    lap(24_000, "q", 0, "a", kart: "9"), lap(24_500, "q", 0, "a", kart: "9"),
                    lap(21_000, "r", 0, "b"), lap(21_100, "s", 0, "b"), lap(29_000, "p", 0, "c"),
                    lap(10_000, "0", 0, "d"), lap(0, "p", 0, "e"), lap(1, "x", 0, " "),
                    lap(20_000, "x", 0, "f", layout: "B"), lap(20_000, "y", 0, "f", kart: "8")]
        let result = Pace.benchmarks(samples: rows)
        #expect(Set(result.keys) == ["7", "9"])
        let seven = try #require(result["7"]?.first)
        #expect(seven.fastestMS == 29_000 && seven.drivers == 1 && seven.secondDriverMS == nil)
        #expect(result["9"]?.first?.fastestMS == 24_000)
    }

    @Test func differentSourcesAndLayoutsNeverSupplyTheThirdDriver() throws {
        let rows = [lap(30_000, "p", 0, "a"), lap(30_200, "q", 1, "b", layout: " A "),
                    lap(29_000, "r", 2, "c", layout: "B"), lap(29_200, "r", 2, "d", layout: nil),
                    lap(29_100, "r", 2, "e", source: .activityBoxLive)]
        let result = try #require(Pace.benchmarks(samples: rows)["7"])
        #expect(result.count == 4)
        #expect(result.allSatisfy { $0.threeDriverMS == nil && $0.medianDailyBestMS == nil })
        #expect(result.first { $0.source == .activityBoxSaved && $0.configuration == "A" }?.secondDriverMS == 30_200)
        #expect(result.map(\.fastestMS) == Pace.benchmarks(samples: rows.reversed())["7"]?.map(\.fastestMS))
    }
}
