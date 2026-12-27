import Foundation
import KartingCore
import Testing

struct KartPaceTests {
    typealias Pace = KartPaceAdjustment
    private func lap(_ kart: String, _ ms: Int, _ driver: String = "pilot", day: Int = 0,
                     heat: String? = nil, layout: String = "A") -> Pace.Sample {
        .init(kart: kart, driver: .activityBox(driver), source: .activityBoxSaved,
              date: Date(timeIntervalSince1970: Double(day) * 86400 + 3600),
              configuration: layout, heatID: heat ?? kart, time: ms)
    }

    @Test func sparseEvidenceIsShrunkAndOutliersCannotDominate() throws {
        let pair = [lap("1", 30000), lap("2", 31000)]
        let original = try #require(Pace.scores(samples: pair)["1"])
        let sparse = try #require(Pace.scores(samples: pair, method: .balanced)["1"])
        #expect(original.percent < sparse.percent && sparse.percent < 0)
        let fleet = (1...6).flatMap { [lap("1", 30000, "p\($0)"), lap("2", 31000, "p\($0)")] }
        let many = try #require(Pace.scores(samples: fleet, method: .balanced)["1"])
        #expect(many.percent < sparse.percent)
        let noisy = fleet + [lap("1", 490000), lap("2", 31000)]
        let robust = try #require(Pace.scores(samples: noisy, method: .balanced)["1"])
        #expect(robust.percent < 0)
        #expect(robust.drivers == 7)
        #expect(robust.percent == Pace.scores(samples: noisy.reversed(), method: .balanced)["1"]?.percent)
    }

    @Test func recencyUsesLatestComparableDayInEachFleet() throws {
        let changed = [lap("1", 30000), lap("2", 31000), lap("1", 31000, day: 6), lap("2", 30000, day: 6)]
        let extra = [lap("1", 25000, day: 15), lap("3", 40000, day: 20), lap("4", 42000, day: 20)]
        let balanced = try #require(Pace.scores(samples: changed, method: .balanced)["1"])
        let recent = try #require(Pace.scores(samples: changed, method: .recent)["1"])
        #expect(balanced.percent == 0)
        #expect(recent.percent > 0)
        #expect(recent.percent == Pace.scores(samples: changed + extra, method: .recent)["1"]?.percent)
        #expect(recent.drivers == 1 && recent.comparisons == 2)
    }

    @Test func newMethodsRejectAmbiguousHeatsAndKeepDayAndLayoutBoundaries() throws {
        let pair = [lap("1", 30000), lap("2", 31000)]
        let invalid = [lap("1", 20000, heat: "swap"), lap("3", 29000, heat: "swap"),
                       lap("4", 30000, layout: "B"), lap("5", 31000, day: 1),
                       lap("6", 30000, "0"), lap("7", 29000, "0"), lap("8", 0)]
        for method in [Pace.Method.balanced, .recent] {
            let scores = Pace.scores(samples: pair + invalid + pair + [lap("1", 50000)], method: method)
            #expect(Set(scores.keys) == ["1", "2"])
            #expect(scores["1"]?.percent == Pace.scores(samples: pair, method: method)["1"]?.percent)
            #expect(scores["1"]?.comparisons == 1)
            #expect(scores["1"]?.sources == [.activityBoxSaved])
        }
    }
}
