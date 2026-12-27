import Foundation

extension KartPaceAdjustment {
    /// An opt-in description of past races. It neither identifies vehicle classes nor changes rankings.
    public struct Trend: Encodable, Sendable {
        public struct Peer: Encodable, Sendable {
            public let kart: String
            public let heats: Int
        }

        public struct Change: Encodable, Sendable {
            /// Relative lap time change in percent. Negative means quicker compared with the same peers.
            public let percent: Double
            public let earlierDrivers: Int
            public let recentDrivers: Int
            public let opponents: Int
            public let agreeing: Int
        }

        public let daysPerWindow: Int
        public let peers: [Peer]
        public let change: Change?
    }

    private struct HeatKey: Hashable {
        let source: DataSource
        let configuration: String?
        let day: Date
        let id: String
    }

    private struct Stratum: Hashable {
        let source: DataSource
        let configuration: String?
        let first: Bool
    }

    private struct Gap {
        let day: Date
        let driver: Driver
        let value: Double
    }

    /// Use two equal, completed Moscow-day windows inside the selected rolling period.
    /// No comparisons are possible for a single day. Supply samples from one club.
    public static func trends(samples: [Sample], period: TimingPeriod, now: Date) -> [String: Trend] {
        let days = (period.days - 1) / 2
        guard days > 0, now.timeIntervalSince1970.isFinite else { return [:] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ArchiveTime.moscow
        let end = calendar.startOfDay(for: now)
        guard let middle = calendar.date(byAdding: .day, value: -days, to: end),
              let start = calendar.date(byAdding: .day, value: -days, to: middle) else { return [:] }
        let visits = contexts(samples.filter { (start..<end).contains($0.date) })
        var heats = [String: Set<HeatKey>]()
        var evidence = [String: [String: [Stratum: [Gap]]]]()
        for (context, rows) in visits {
            let byKart = runsByKart(rows, allowAmbiguous: false)
            for (kart, runs) in byKart {
                for run in runs {
                    heats[kart, default: []].insert(HeatKey(source: context.source, configuration: context.configuration,
                                                           day: context.day, id: run.heatID))
                }
            }
            guard byKart.count >= 2 else { continue }
            let stints = byKart.compactMap { Stint($0.key, $0.value) }
            for kart in stints {
                for peer in stints where kart.last < peer.first || peer.last < kart.first {
                    let value = log(kart.pace / peer.pace)
                    guard abs(value) <= 0.08 else { continue }
                    let key = Stratum(source: context.source, configuration: context.configuration, first: kart.last < peer.first)
                    let gap = Gap(day: context.day, driver: context.driver, value: value)
                    evidence[kart.kart, default: [:]][peer.kart, default: [:]][key, default: []].append(gap)
                }
            }
        }

        var result = [String: Trend]()
        for (kart, starts) in heats where starts.count >= 3 {
            var peers = [Trend.Peer]()
            for (other, runs) in heats where other != kart && runs.count >= 3 {
                let common = starts.intersection(runs)
                // At least three shared races across two days and 20% of the smaller history.
                guard common.count >= 3, common.count * 5 >= min(starts.count, runs.count),
                      Set(common.map(\.day)).count >= 2 else { continue }
                peers.append(.init(kart: other, heats: common.count))
            }
            guard !peers.isEmpty else { continue }
            peers.sort {
                (-$0.heats, Int($0.kart) ?? Int.max, $0.kart) < (-$1.heats, Int($1.kart) ?? Int.max, $1.kart)
            }
            let change = paceChange(peers: peers, evidence: evidence[kart] ?? [:], middle: middle)
            result[kart] = Trend(daysPerWindow: days, peers: peers, change: change)
        }
        return result
    }

    private static func paceChange(peers: [Trend.Peer], evidence: [String: [Stratum: [Gap]]], middle: Date) -> Trend.Change? {
        func typical(_ gaps: [Gap]) -> Double {
            let byDriver = Dictionary(grouping: gaps, by: \.driver)
            return median(byDriver.values.map { median($0.map(\.value)) })
        }

        var earlier = [Gap]()
        var recent = [Gap]()
        var shifts = [Double]()
        for peer in peers {
            guard let comparisons = evidence[peer.kart] else { continue }
            var matched = [Double]()
            for gaps in comparisons.values {
                let before = gaps.filter { $0.day < middle }
                let after = gaps.filter { $0.day >= middle }
                // Compare like-for-like driving orders, sources and layouts across the two windows.
                guard !before.isEmpty, !after.isEmpty else { continue }
                matched.append(typical(after) - typical(before))
                earlier += before
                recent += after
            }
            if !matched.isEmpty { shifts.append(median(matched)) }
        }

        let oldCount = Set(earlier.map(\.driver)).count
        let newCount = Set(recent.map(\.driver)).count
        guard shifts.count >= 3, min(oldCount, newCount) >= 5,
              Set(earlier.map(\.day)).count >= 2, Set(recent.map(\.day)).count >= 2 else { return nil }
        let change = median(shifts)
        let percent = (expm1(change) * 1000).rounded() / 10
        let agreement = shifts.filter { $0 * change > 0 }.count
        return Trend.Change(percent: percent == 0 ? 0 : percent, earlierDrivers: oldCount, recentDrivers: newCount,
                            opponents: shifts.count, agreeing: agreement)
    }
}
