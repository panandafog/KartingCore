import Foundation

public struct RacePace: Sendable, Codable {
    public let count: Int
    public let median: Int
    public let nearBest: Int
    public let bestThree: Int?

    public init?(_ laps: [LapResult]) {
        let times = laps.filter { $0.countsForRace && $0.isPaceLap }.compactMap(\.time).filter { $0 > 0 }.sorted()
        guard let best = times.first, times.count >= 2 else { return nil }
        count = times.count
        let lower = times[(times.count - 1) / 2]
        let upper = times[times.count / 2]
        median = lower + (upper - lower) / 2
        nearBest = times.count { $0 - best <= 500 }
        bestThree = times.count >= 3 ? Int(exactly: (times.prefix(3).reduce(0.0) { $0 + Double($1) } / 3).rounded()) : nil
    }

    public struct Entry: Identifiable, Sendable {
        public let driver: DriverResult
        public let index: Int
        public let pace: RacePace
        public let gap: Int
        public var id: Int { driver.id }
    }

    public static func comparison(_ drivers: [DriverResult]) -> [Entry] {
        let eligible = drivers.enumerated().compactMap { index, driver -> (Int, RacePace)? in
            guard let pace = RacePace(driver.lapResults) else { return nil }
            return (index, pace)
        }
        guard let fastest = eligible.map({ $0.1.median }).min() else { return [] }
        return eligible.map { index, pace in
            Entry(driver: drivers[index], index: index, pace: pace, gap: pace.median - fastest)
        }.sorted { ($0.gap, $0.id) < ($1.gap, $1.id) }
    }
}

public struct LapSummary: Sendable {
    public let count: Int
    public let best: Int
    public let mean: Int

    public init?(_ times: [Int]) {
        let valid = times.filter { $0 > 0 }
        guard let best = valid.min(),
              let mean = Int(exactly: (valid.reduce(0.0) { $0 + Double($1) } / Double(valid.count)).rounded()) else { return nil }
        count = valid.count
        self.best = best
        self.mean = mean
    }
}

public struct PersonalRaceStats: Sendable {
    public let positions: [Int]
    public let laps: LapSummary?
    public let dates: Set<String>
    public var best: Int? { laps?.best }

    public init(_ races: [ActivityBoxRaceSummary]) {
        self.init(positions: races.compactMap(\.finishPosition), times: races.compactMap(\.personalBestLap),
                  dates: races.compactMap(\.startedAt))
    }

    public init(positions: [Int], times: [Int], dates: [Date]) {
        self.positions = positions.filter { $0 > 0 }
        laps = LapSummary(times)
        self.dates = Set(dates.map { $0.formatted(ArchiveTime.archiveDate) })
    }

    public var podiums: Int { positions.count { $0 <= 3 } }
    public var wins: Int { positions.count { $0 == 1 } }
    public var average: Double? {
        positions.isEmpty ? nil : positions.reduce(0.0) { $0 + Double($1) } / Double(positions.count)
    }
}
