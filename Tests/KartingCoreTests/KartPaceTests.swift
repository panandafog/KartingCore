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

extension KartPaceTests {
    private func stint(_ kart: String, _ ms: Int, _ hour: Int, _ driver: String = "p", day: Int = 0) -> Pace.Sample {
        .init(kart: kart, driver: .activityBox(driver), source: .activityBoxSaved,
              date: Date(timeIntervalSince1970: Double(day * 86400 + hour * 3600)),
              configuration: "A", heatID: "\(hour)", time: ms)
    }

    @Test func directMatchesCountEachDriverOnceAndReverseTheOrder() throws {
        let rows = [stint("1", 31000, 1), stint("2", 30000, 2), stint("1", 30000, 1, day: 2), stint("2", 29500, 2, day: 2),
                    stint("2", 31000, 1, "q"), stint("1", 30000, 2, "q"), stint("1", 29000, 1, "r"), stint("2", 29000, 2, "r")]
        let result = Pace.headToHead(samples: rows + rows.reversed() + [stint("1", 90000, 1)])
        let a = try #require(result["1"]?.first)
        let b = try #require(result["2"]?.first)
        #expect(a.opponent == "2" && b.opponent == "1")
        #expect(a.wins == 1 && a.losses == 1 && a.ties == 1 && a.drivers == 3)
        #expect(a.gapMS == 0 && b.gapMS == 0)
        #expect(a.earlier?.drivers == 2 && a.earlier?.gapMS == 375)
        #expect(a.later?.drivers == 1 && a.later?.gapMS == -1000)
        #expect(b.earlier?.gapMS == 1000 && b.later?.gapMS == -375)
    }

    @Test func interleavedAndSimultaneousRunsHaveNoAssumedOrder() throws {
        let rows = [stint("1", 30000, 1), stint("2", 31000, 2), stint("1", 30400, 3)]
        let a = try #require(Pace.headToHead(samples: rows)["1"]?.first)
        #expect(a.earlier == nil && a.later == nil)
        #expect(a.gapMS == -800 && a.wins == 1)
        let b = try #require(Pace.headToHead(samples: [lap("1", 29000), lap("2", 32000)])["2"]?.first)
        #expect(b.earlier == nil && b.later == nil && b.losses == 1 && b.gapMS == 3000)
    }

    @Test func directMatchesDoNotFollowIndirectLinksOrAmbiguousResults() {
        let rows = [lap("2", 30000), lap("1", 31000), lap("2", 30000, "q"), lap("3", 29000, "q"),
                    lap("4", 30000, day: 1), lap("5", 30000, layout: "B"),
                    lap("6", 30000, heat: "swap"), lap("7", 29000, heat: "swap"),
                    lap("8", 31000, "0"), lap("9", 30000, "0")]
        let result = Pace.headToHead(samples: rows)
        #expect(Set(result.keys) == ["1", "2", "3"])
        #expect(result["1"]?.map(\.opponent) == ["2"])
        #expect(result["2"]?.map(\.opponent) == ["1", "3"])
    }

    @Test func directOpponentsAreSortedBySupportThenNumericID() {
        let rows = [lap("10", 31000), lap("2", 31000), lap("1", 31000), lap("11", 30000),
                    lap("11", 30000, "other"), lap("1", 31000, "other")]
        #expect(Pace.headToHead(samples: rows)["1"]?.map(\.opponent) == ["11", "2", "10"])
    }
}
