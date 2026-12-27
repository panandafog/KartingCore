import Foundation

extension KartPaceAdjustment {
    /// Historical reference times from identifiable, unambiguous results. Lower is faster.
    public struct Benchmark: Sendable {
        public struct DailyBest: Sendable {
            /// Start of the Moscow calendar day, regardless of the phone's time zone.
            public let day: Date
            public let timeMS: Int
        }

        public let source: DataSource
        public let configuration: String?
        public let drivers: Int
        /// Chronological, one point per observed day. Missing days are not interpolated.
        public let dailyBests: [DailyBest]
        public var days: Int { dailyBests.count }
        public let fastestMS: Int
        /// Best time reached by a second distinct driver. Can equal fastestMS.
        public let secondDriverMS: Int?
        /// At least three distinct drivers set this time or faster.
        public let threeDriverMS: Int?
        /// Each active Moscow day contributes one best lap. Requires three active days.
        public let medianDailyBestMS: Double?
    }

    private struct BenchmarkScope: Hashable {
        let source: DataSource
        let configuration: String?
    }

    private struct BenchmarkHeat: Hashable {
        let source: DataSource
        let day: Date
        let id: String
    }

    private struct Benchmarks {
        var drivers = [Driver: Int]()
        var days = [Date: Int]()

        mutating func record(_ ms: Int, driver: Driver, day: Date) {
            drivers[driver] = min(drivers[driver] ?? Int.max, ms)
            days[day] = min(days[day] ?? Int.max, ms)
        }

        func result(scope: BenchmarkScope) -> Benchmark {
            let best = drivers.values.sorted()
            let daily = days.sorted { $0.key < $1.key }.map { Benchmark.DailyBest(day: $0.key, timeMS: $0.value) }
            return Benchmark(source: scope.source, configuration: scope.configuration, drivers: best.count,
                             dailyBests: daily, fastestMS: best[0], secondDriverMS: best.dropFirst().first,
                             threeDriverMS: best.dropFirst(2).first,
                             medianDailyBestMS: days.count >= 3 ? median(days.values.map(Double.init)) : nil)
        }
    }

    /// Opt-in calculation for one club. Each kart has a separate result per source and layout.
    /// No time is suppressed for being unusually fast or slow. Rankings are unchanged.
    public static func benchmarks(samples: [Sample]) -> [String: [Benchmark]] {
        typealias Run = (driver: Driver, kart: String, ms: Int, layout: String?)
        var heats = [BenchmarkHeat: [Run]]()
        for (context, samples) in contexts(samples) {
            for sample in samples {
                guard !sample.heatID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !sample.kart.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let heat = BenchmarkHeat(source: context.source, day: context.day, id: sample.heatID)
                heats[heat, default: []].append((context.driver, sample.kart, sample.time, context.configuration))
            }
        }
        var totals = [String: [BenchmarkScope: Benchmarks]]()
        for (heat, rows) in heats {
            guard Set(rows.map(\.layout)).count == 1 else { continue }
            let drivers = Dictionary(grouping: rows, by: \.driver).mapValues { Set($0.map(\.kart)) }
            let karts = Dictionary(grouping: rows, by: \.kart).mapValues { Set($0.map(\.driver)) }
            for run in rows where drivers[run.driver]?.count == 1 && karts[run.kart]?.count == 1 {
                let key = BenchmarkScope(source: heat.source, configuration: run.layout)
                totals[run.kart, default: [:]][key, default: Benchmarks()].record(run.ms, driver: run.driver, day: heat.day)
            }
        }
        return totals.mapValues { groups in
            groups.map { $0.value.result(scope: $0.key) }.sorted {
                (String(describing: $0.source), $0.configuration == nil ? 0 : 1, $0.configuration ?? "") <
                (String(describing: $1.source), $1.configuration == nil ? 0 : 1, $1.configuration ?? "")
            }
        }
    }
}
