import Foundation
import KartingCore
import Testing

struct KartCrossoverTests {
    typealias Pace = KartPaceAdjustment

    private func lap(_ kart: String, _ pilot: String, _ ms: Int, _ minute: Int, heat: String? = nil,
                     layout: String? = "A", source: DataSource = .activityBoxSaved) -> Pace.Sample {
        .init(kart: kart, driver: .activityBox(pilot), source: source,
              date: Date(timeIntervalSince1970: Double(minute * 60)), configuration: layout,
              heatID: heat ?? "h\(minute)", time: ms)
    }

    private func square(_ n: Int, start: Int = 0, shock: Int = 0, flat: Bool = false) -> [Pace.Sample] {
        var rows = [Pace.Sample]()
        for h in 0..<n {
            for d in 0..<n {
                let k = (d + h) % n
                var time = 30_000 + d * 200 + h * 100
                if !flat { time += k * 18 }
                if h == 2 && d == 2 { time += shock }
                rows.append(lap(String(k + 1), "d\(d)", time, start + h * 10))
            }
        }
        return rows
    }

    @Test func mirroredSwapsCancelACommonChangeInConditions() throws {
        let first = [lap("1", " x ", 30_100, 0), lap("2", "y", 31_000, 0)]
        let second = [lap("1", "y", 30_600, 45, layout: " A "), lap("2", "x", 29_500, 45)]
        let rows = first + second + first + [lap("1", "x", 34_000, 0)]
        let result = Pace.crossovers(samples: rows.reversed())
        let pair = try #require(result.swaps.first)
        #expect(result.swaps.count == 1 && result.rotations.isEmpty)
        #expect(pair.kart == "1" && pair.opponent == "2")
        #expect(pair.gapMS == 100 && !pair.agree)
        #expect(pair.lastStart.timeIntervalSince(pair.firstStart) == 2700)
        let fast = [lap("1", "y", 30_500, 17), lap("2", "x", 30_300, 17)]
        let good = try #require(Pace.crossovers(samples: first + fast).swaps.first)
        #expect(good.agree && good.gapMS == -350)
    }

    @Test func swapsUseTheLatestUnspentFirstResultForEachPilot() {
        func heat(_ minute: Int, _ swap: Bool) -> [Pace.Sample] {
            [lap("1", swap ? "y" : "x", 30_000, minute), lap("2", swap ? "x" : "y", 31_000, minute)]
        }
        let rows = heat(0, false) + heat(10, false) + heat(20, true) + heat(30, true) + heat(40, false)
        let swaps = Pace.crossovers(samples: rows.reversed()).swaps
        #expect(swaps.map { $0.firstStart.timeIntervalSince1970 } == [600, 0])
        #expect(swaps.map { $0.lastStart.timeIntervalSince1970 } == [1200, 1800])
    }

    @Test func insightMirrorsBothDriverGapsAndSeparatesLayoutsAndSources() throws {
        let swap = [lap("1", "x", 30_100, 0), lap("2", "y", 31_000, 0),
                    lap("1", "y", 30_500, 10), lap("2", "x", 30_300, 10)]
        let different = [lap("1", "x", 31_000, 20, layout: "B"), lap("1", "y", 31_100, 30, layout: "B"),
                         lap("1", "z", 31_300, 40, layout: "B"), lap("1", "w", 31_200, 50, layout: "B")]
        let otherSource = different.map { _ in lap("1", "x", 21_000, 1, source: .activityBoxLive) }
        let series = square(3, start: 60)
        let rows = Pace.insights(samples: (swap + different + otherSource + series).reversed())
        let one = try #require(rows["1"])
        #expect(one.map(\.benchmark.configuration) == ["A", "B"])
        #expect(one[1].swaps.isEmpty && one[1].rotations.isEmpty)
        let first = try #require(one.first?.swaps.first)
        let second = try #require(rows["2"]?.first?.swaps.first)
        #expect(first.kartFirstMS == -200 && first.opponentFirstMS == -500 && first.gapMS == -350)
        #expect(second.kartFirstMS == 500 && second.opponentFirstMS == 200 && second.gapMS == 350)
        #expect(second.kart == first.opponent && second.opponent == first.kart && second.agree)
        #expect(Set(rows.keys) == ["1", "2", "3"])
        #expect(rows.values.allSatisfy { $0.first?.rotations.count == 1 })
        #expect(rows["3"]?.first?.swaps.isEmpty == true)
    }

    @Test func twoDriversCanShowAnExchangeWithoutCreatingAThreeDriverTime() throws {
        let rows = [lap("1", "x", 30_100, 0), lap("2", "y", 30_000, 0),
                    lap("1", "y", 30_000, 10), lap("2", "x", 30_100, 10)]
        let result = try #require(Pace.insights(samples: rows)["2"]?.first)
        #expect(result.benchmark.threeDriverMS == nil && result.benchmark.days == 1)
        #expect(result.swaps.count == 1 && result.swaps[0].gapMS == 0 && !result.swaps[0].agree)
    }

    @Test func swapsCannotCrossBoundariesOrUseAmbiguousAssignments() {
        let first = [lap("1", "x", 30_000, 0), lap("2", "y", 31_000, 0)]
        let second = [lap("1", "y", 30_300, 20), lap("2", "x", 31_200, 20)]
        let bad = [
            [lap("1", "y", 30_000, 46), lap("2", "x", 31_000, 46)],
            [lap("1", "y", 30_000, 0, heat: "other"), lap("2", "x", 31_000, 0, heat: "other")],
            [lap("1", "y", 30_000, 10, heat: "h0"), lap("2", "x", 31_000, 10, heat: "h0")],
            [lap("1", "y", 30_000, 10, layout: "B"), lap("2", "x", 31_000, 10, layout: "B")],
            [lap("1", "y", 30_000, 10, source: .activityBoxLive), lap("2", "x", 31_000, 10, source: .activityBoxLive)],
            [lap("1", "y", 30_000, 20), lap("2", "x", 31_000, 20, layout: nil)],
            [lap("1", "y", 30_000, 20), lap("2", "z", 31_000, 20)],
            second + [lap("3", "x", 31_000, 20)],
            second + [lap("1", "z", 33_000, 20)],
            second + [lap("3", "0", 25_000, 20)],
            second + [lap("3", "z", 0, 20)]
        ]
        for rows in bad { #expect(Pace.crossovers(samples: first + rows).swaps.isEmpty) }
        let previousDay = [lap("1", "x", 30_000, -181), lap("2", "y", 31_000, -181)]
        let midnight = [lap("1", "y", 30_000, -180), lap("2", "x", 31_000, -180)]
        #expect(Pace.crossovers(samples: previousDay + midnight).swaps.isEmpty)
    }

    @Test func wholeRotationsSeparateDriverKartAndHeatEffectsWithoutSharingSwaps() throws {
        let rows = square(4)
        let all = Pace.crossovers(samples: rows + rows.reversed())
        #expect(all.swaps.isEmpty && all.rotations.count == 1)
        let result = try #require(all.rotations.first)
        #expect(result.meanMS == 30_477)
        #expect(result.entries.map(\.deltaMS) == [-27, -9, 9, 27])
        #expect(result.entries.map(\.rankRange) == [1...1, 2...2, 3...3, 4...4])
        #expect(result.pairs.count == 6)
        #expect(result.pairs.allSatisfy { $0.gapRangeMS.lowerBound == $0.gapRangeMS.upperBound })
        #expect(result.testedPairs == 24 && result.correctPairs == 14 && result.predictedTies == 0)
    }

    @Test func estimatesMatchIndependentLeastSquaresRefitsAfterAPerturbation() throws {
        // Reference values from solving the full dummy-variable model after each of eight deletions.
        let result = try #require(Pace.crossovers(samples: square(4, shock: 500).reversed()).rotations.first)
        #expect(result.entries.map(\.kart) == ["2", "3", "4", "1"])
        #expect(result.entries.map(\.rankRange) == [1...3, 1...3, 2...4, 1...4])
        let pair = try #require(result.pairs.first { $0.kart == "2" && $0.opponent == "1" })
        #expect(pair.gapRangeMS == -169.5...18)
        #expect(pair.wins + pair.losses + pair.ties == 4)
        #expect(result.testedPairs == 24 && result.correctPairs == 11 && result.predictedTies == 0)
    }

    @Test func tiesAreNotBrokenByKartNumbers() throws {
        let result = try #require(Pace.crossovers(samples: square(3, flat: true)).rotations.first)
        #expect(result.entries.allSatisfy { $0.rankRange == 1...3 && $0.deltaMS == 0 })
        #expect(result.testedPairs == 9 && result.predictedTies == 9 && result.correctPairs == 0)
        var same = [Pace.Sample]()
        for h in 0..<3 {
            for d in 0..<3 { same.append(lap(String((h + d) % 3), "d\(d)", 30_000, h)) }
        }
        let identical = try #require(Pace.crossovers(samples: same).rotations.first)
        #expect(identical.testedPairs == 0 && identical.pairs.allSatisfy { $0.ties == 3 })
    }

    @Test func rotationSearchSlidesPastQualifyingButCannotSkipMissingHeats() throws {
        let qualifying = [lap("1", "d0", 31_000, 0), lap("2", "d1", 34_000, 0), lap("3", "d2", 28_000, 0)]
        let races = square(3, start: 10)
        let block = try #require(Pace.crossovers(samples: qualifying + races).rotations.first)
        #expect(block.firstStart.timeIntervalSince1970 == 600)
        #expect(Pace.crossovers(samples: races + square(3, start: 40)).rotations.count == 2)
        #expect(Pace.crossovers(samples: races + [lap("1", "d0", 31_000, 25)]).rotations.isEmpty)
        #expect(Pace.crossovers(samples: Array(races.dropLast())).rotations.isEmpty)
        #expect(Pace.crossovers(samples: qualifying + Array(races.prefix(6))).rotations.isEmpty)
        #expect(Pace.crossovers(samples: square(3, start: -195)).rotations.isEmpty)
        #expect(Pace.crossovers(samples: qualifying + Array(square(3, start: 40).dropFirst(3))).rotations.isEmpty)
    }

    @Test func mixedClubsInvalidateEvenAnOtherwiseCompleteBlock() throws {
        let samples = try [RaceTrack.premium, .drive].map { track in
            let reference = try #require(TimingProfileReference(track: track, kind: .driver, id: 1))
            return Pace.Sample(kart: "1", driver: .archive(reference), source: .publicArchive, date: .distantPast,
                               configuration: nil, heatID: "heat", time: 30_000)
        }
        let result = Pace.crossovers(samples: square(3) + samples)
        #expect(result.rotations.isEmpty && result.swaps.isEmpty)
    }
}
