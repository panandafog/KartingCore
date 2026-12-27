import Foundation

extension KartPaceAdjustment {
    /// Historical evidence for a single club. Only call this for the opt-in experiment.
    public struct Crossovers: Sendable {
        public struct Swap: Sendable {
            public let source: DataSource
            public let configuration: String?
            public let firstStart: Date
            public let lastStart: Date
            public let kart: String
            public let opponent: String
            /// Time on kart minus time on opponent for the driver who used kart first.
            public let kartFirstMS: Double
            /// Same sign convention for the driver who used opponent first.
            public let opponentFirstMS: Double
            /// Mean of the two drivers' differences in ms. Negative favors kart.
            public var gapMS: Double { (kartFirstMS + opponentFirstMS) / 2 }
            /// Both drivers set a strictly quicker time on the same kart.
            public var agree: Bool { kartFirstMS * opponentFirstMS > 0 }

            var reversed: Self {
                .init(source: source, configuration: configuration, firstStart: firstStart, lastStart: lastStart,
                      kart: opponent, opponent: kart, kartFirstMS: -opponentFirstMS, opponentFirstMS: -kartFirstMS)
            }
        }

        public struct Rotation: Sendable {
            public struct Entry: Sendable {
                public let kart: String
                /// Mean best lap minus the mean across this rotation, in ms.
                public let deltaMS: Double
                /// Includes ties and refits dropping one driver or one heat at a time.
                public let rankRange: ClosedRange<Int>
            }

            public struct Pair: Sendable {
                public let kart: String
                public let opponent: String
                public let wins: Int
                public let losses: Int
                public let ties: Int
                /// Sensitivity of the fitted gap in ms. This is not a confidence interval.
                public let gapRangeMS: ClosedRange<Double>
            }

            public let source: DataSource
            public let configuration: String?
            public let firstStart: Date
            public let lastStart: Date
            public let meanMS: Double
            public let entries: [Entry]
            public let pairs: [Pair]
            /// Within-series predictions for drivers withheld from the fit. Observed ties are skipped.
            public let testedPairs: Int
            public let correctPairs: Int
            public let predictedTies: Int
        }

        public fileprivate(set) var swaps = [Swap]()
        public fileprivate(set) var rotations = [Rotation]()
    }

    /// Find non-overlapping complete rotations first, then reciprocal swaps in the remaining heats.
    /// No driver identifiers leave this calculation. No results feed back into scores.
    public static func crossovers(samples: [Sample]) -> Crossovers {
        var result = Crossovers()
        guard hasSingleTrack(samples) else { return result }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ArchiveTime.moscow
        let sources = Dictionary(grouping: samples, by: \.source)
        for source in sources.keys.sorted(by: { String(describing: $0) < String(describing: $1) }) {
            let rows = sources[source, default: []].filter { $0.date.timeIntervalSince1970.isFinite }
            let days = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.date) }
            for day in days.keys.sorted() {
                let runs = days[day, default: []]
                let ids = Dictionary(grouping: runs, by: \.heatID)
                let heats = Dictionary(grouping: runs, by: \.date).sorted { $0.key < $1.key }.map { start, entries in
                    // One start per heat and one heat per start. Invalid or partial heats break a rotation.
                    let consistent = ids[entries[0].heatID]?.count == entries.count
                    return ExchangeHeat(start: start, rows: consistent ? entries : [], calendar: calendar)
                }
                result.scan(heats, source: source)
            }
        }
        result.rotations.sort { $0.firstStart < $1.firstStart }
        result.swaps.sort { $0.lastStart < $1.lastStart }
        return result
    }

    fileprivate struct ExchangeHeat {
        let start: Date
        let layout: String?
        let driver: [String: Driver]
        let kart: [Driver: String]
        let times: [String: Double]

        init(start: Date, rows: [Sample], calendar: Calendar) {
            self.start = start
            layout = rows.first?.configuration?.trimmingCharacters(in: .whitespacesAndNewlines)
            var drivers = [String: Driver]()
            var karts = [Driver: String]()
            var best = [String: Double]()
            for row in rows {
                guard let context = context(for: row, calendar: calendar), context.configuration == layout,
                      row.heatID == rows.first?.heatID, !row.heatID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !row.kart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      drivers[row.kart] == nil || drivers[row.kart] == context.driver,
                      karts[context.driver] == nil || karts[context.driver] == row.kart else {
                    driver = [:]
                    kart = [:]
                    times = [:]
                    return
                }
                drivers[row.kart] = context.driver
                karts[context.driver] = row.kart
                best[row.kart] = min(best[row.kart] ?? .infinity, Double(row.time))
            }
            driver = drivers
            kart = karts
            times = best
        }
    }
}

private extension KartPaceAdjustment.Crossovers {
    typealias Heat = KartPaceAdjustment.ExchangeHeat
    static var maxInterval: TimeInterval { 45 * 60 }

    mutating func scan(_ heats: [Heat], source: DataSource) {
        var used = [Int: Set<String>]()
        var index = 0
        while index < heats.count {
            let count = heats[index].times.count
            if count >= 3, count <= heats.count - index,
               let block = Rotation(Array(heats[index..<(index + count)]), source: source) {
                rotations.append(block)
                for i in index..<(index + count) { used[i] = Set(heats[i].times.keys) }
                index += count
            } else {
                // A qualifying heat can have the same assignments as the first race.
                index += 1
            }
        }

        // Earliest completion first. Prefer the closest available start and never reuse a result.
        for (j, second) in heats.enumerated() where second.times.count >= 2 {
            let names = second.times.keys.sorted { (Int($0) ?? Int.max, $0) < (Int($1) ?? Int.max, $1) }
            for i in (0..<j).reversed() {
                let first = heats[i]
                if second.start.timeIntervalSince(first.start) > Self.maxInterval { break }
                guard first.layout == second.layout else { continue }
                for a in names {
                    guard let driver = first.driver[a], let b = second.kart[driver], a != b,
                          first.driver[b] == second.driver[a],
                          used[i, default: []].isDisjoint(with: [a, b]), used[j, default: []].isDisjoint(with: [a, b]),
                          let one = first.times[a], let two = first.times[b],
                          let three = second.times[a], let four = second.times[b] else { continue }
                    swaps.append(.init(source: source, configuration: first.layout, firstStart: first.start,
                                       lastStart: second.start, kart: a, opponent: b,
                                       kartFirstMS: one - four, opponentFirstMS: three - two))
                    used[i, default: []].formUnion([a, b])
                    used[j, default: []].formUnion([a, b])
                }
            }
        }
    }
}

private extension KartPaceAdjustment.Crossovers.Rotation {
    init?(_ heats: [KartPaceAdjustment.ExchangeHeat], source: DataSource) {
        let n = heats.count
        let first = heats[0]
        let names = first.driver.keys.sorted { (Int($0) ?? Int.max, $0) < (Int($1) ?? Int.max, $1) }
        let drivers = Dictionary(uniqueKeysWithValues: names.enumerated().map { (first.driver[$0.element]!, $0.offset) })
        var times = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var starts = Array(repeating: Array(repeating: 0, count: n), count: n)
        var heatSum = Array(repeating: 0.0, count: n)
        var driverSum = heatSum
        var kartSum = heatSum
        for (h, heat) in heats.enumerated() {
            guard heat.layout == first.layout, heat.times.count == n,
                  h == 0 || heat.start.timeIntervalSince(heats[h - 1].start) <= KartPaceAdjustment.Crossovers.maxInterval
            else { return nil }
            for (k, name) in names.enumerated() {
                guard let driver = heat.driver[name], let d = drivers[driver], let ms = heat.times[name],
                      times[k][d] == 0 else { return nil }
                times[k][d] = ms
                starts[k][d] = h
                heatSum[h] += ms
                driverSum[d] += ms
                kartSum[k] += ms
            }
        }

        // Every driver and heat occurs once per kart. The full additive fit is the column mean.
        // On deletion each remaining kart is missing one heat (or one driver). The two coupled
        // normal equations have diagonal n-1 and off-diagonal -1. Solve them for each missing
        // cell, using only sums of retained times. Keep the integer numerators until reporting.
        let count = Double(n)
        let total = kartSum.reduce(0, +)
        var fits = Array(repeating: Array(repeating: 0.0, count: n * 2), count: n)
        let divisor = count * (count - 2)
        for k in names.indices {
            for d in names.indices {
                let h = starts[k][d]
                let value = (count - 1) * (kartSum[k] - times[k][d]) + (heatSum[h] - times[k][d]) - (total - driverSum[d])
                fits[k][d] = value
                // The same centered estimate results when dropping heat h instead of driver d.
                fits[k][n + h] = value
            }
        }

        var table = [Entry]()
        var comparisons = [Pair]()
        var tests = 0, correct = 0, tied = 0
        let order = names.indices.sorted { (kartSum[$0], $0) < (kartSum[$1], $1) }
        for (i, k) in order.enumerated() {
            let bestRank = fits[k].indices.map { t in
                1 + names.indices.filter { fits[$0][t] < fits[k][t] }.count
            }.min()!
            let worstRank = fits[k].indices.map { t in
                names.indices.filter { fits[$0][t] <= fits[k][t] }.count
            }.max()!
            let firstRank = 1 + kartSum.filter { $0 < kartSum[k] }.count
            let lastRank = kartSum.filter { $0 <= kartSum[k] }.count
            table.append(.init(kart: names[k], deltaMS: (kartSum[k] * count - total) / (count * count),
                               rankRange: min(firstRank, bestRank)...max(lastRank, worstRank)))
            for other in order.dropFirst(i + 1) {
                var wins = 0, losses = 0
                for d in names.indices {
                    let actual = times[k][d] - times[other][d]
                    if actual == 0 { continue }
                    tests += 1
                    if actual < 0 { wins += 1 } else { losses += 1 }
                    let estimate = fits[k][d] - fits[other][d]
                    if estimate == 0 { tied += 1 } else if estimate.sign == actual.sign { correct += 1 }
                }
                let gap = (kartSum[k] - kartSum[other]) / count
                let gaps = fits[k].indices.map { (fits[k][$0] - fits[other][$0]) / divisor }
                comparisons.append(.init(kart: names[k], opponent: names[other], wins: wins, losses: losses,
                                         ties: n - wins - losses, gapRangeMS: min(gap, gaps.min()!)...max(gap, gaps.max()!)))
            }
        }
        self.init(source: source, configuration: first.layout, firstStart: first.start, lastStart: heats[n - 1].start,
                  meanMS: total / (count * count), entries: table, pairs: comparisons, testedPairs: tests,
                  correctPairs: correct, predictedTies: tied)
    }
}
