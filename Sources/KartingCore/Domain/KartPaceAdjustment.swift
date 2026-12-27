import Foundation

public enum KartPaceAdjustment {
    public enum Driver: Hashable, Sendable {
        case archive(TimingProfileReference)
        case activityBox(String)
    }

    public struct Sample: Sendable {
        let kart: String
        let driver: Driver
        let source: DataSource
        let date: Date
        let configuration: String?
        let heatID: String
        let time: Int

        public init(kart: String, driver: Driver, source: DataSource, date: Date, configuration: String?, heatID: String, time: Int) {
            self.kart = kart
            self.driver = driver
            self.source = source
            self.date = date
            self.configuration = configuration
            self.heatID = heatID
            self.time = time
        }
    }

    public enum Method: String, CaseIterable, Sendable {
        /// Unregularized fit retained for compatibility with existing clients.
        case classic
        /// Limit the influence of large gaps and shrink sparse estimates toward the fleet mean.
        case balanced
        /// Balanced with a two-day half-life, relative to the latest comparison in each fleet.
        case recent
    }

    public struct Score: Sendable {
        public let group: Int
        public let percent: Double
        /// Distinct driver/day/layout/source contexts, not the number of pair combinations.
        public let comparisons: Int
        /// Distinct driver identities in these comparisons. IDs are local to their provider.
        public let drivers: Int
        public let sources: [DataSource]
    }

    struct Context: Hashable {
        let driver: Driver
        let day: Date
        let source: DataSource
        let configuration: String?
    }

    private struct Comparison {
        let other: String
        let difference: Double
        let weight: Double
        let day: Date
    }

    /// Compact evidence that can be passed between the native parser and a platform's batched ranking request.
    public struct ArchiveRun: Codable, Sendable {
        private let driver: TimingProfileReference
        private let date: Date
        private let configuration: String?
        private let heatID: Int
        private let time: Int

        public init?(_ result: TimingProfileResult) {
            guard let driver = result.counterpart, driver.kind == .driver,
                  let date = result.date, result.lapTime > 0 else { return nil }
            self.driver = driver
            self.date = date
            configuration = result.heat.configuration
            heatID = result.heat.id
            time = result.lapTime
        }

        public func sample(kart: String, track: RaceTrack, dates: ClosedRange<Date>, source: DataSource) -> Sample? {
            guard driver.track == track, driver.kind == .driver, driver.id > 0, dates.contains(date) else { return nil }
            return Sample(kart: kart, driver: .archive(driver), source: source, date: date,
                          configuration: configuration, heatID: String(heatID), time: time)
        }
    }

    /// The caller supplies one club's observations at a time. Kart numbers are local to the club.
    public static func scores(samples: [Sample]) -> [String: Score] {
        scores(samples: samples, method: .classic)
    }

    public static func scores(samples: [Sample], method: Method) -> [String: Score] {
        let matched = contexts(samples)
        var graph: [String: [Comparison]] = [:]
        var support: [String: Set<Context>] = [:]
        for (context, samples) in matched {
            let byKart = runsByKart(samples, allowAmbiguous: method == .classic)
            guard byKart.count > 1 else { continue }
            let paces = byKart.map { kart, runs in
                let heats = Dictionary(runs.map { ($0.heatID, $0.time) }, uniquingKeysWith: min)
                return (kart, log(median(heats.values.map(Double.init))))
            }.sorted { $0.0 < $1.0 }
            let share = 1 / Double(paces.count - 1)
            for (index, left) in paces.enumerated() {
                support[left.0, default: []].insert(context)
                for right in paces.dropFirst(index + 1) {
                    let difference = left.1 - right.1
                    // Large differences often describe traffic, stops or a layout change.
                    // Bound each pair's contribution to the right-hand side at 4 log percentage points.
                    let weight = method == .classic || abs(difference) <= 0.04 ? share : share * 0.04 / abs(difference)
                    graph[left.0, default: []].append(.init(other: right.0, difference: difference, weight: weight, day: context.day))
                    graph[right.0, default: []].append(.init(other: left.0, difference: -difference, weight: weight, day: context.day))
                }
            }
        }

        // Separate fleets with no shared comparisons have no common reference pace.
        var remaining = Set(graph.keys)
        var groups: [[String]] = []
        while let seed = remaining.min() {
            var group = [seed]
            remaining.remove(seed)
            var cursor = 0
            while cursor < group.count {
                for edge in graph[group[cursor], default: []] where remaining.remove(edge.other) != nil { group.append(edge.other) }
                cursor += 1
            }
            groups.append(group.sorted())
        }
        groups.sort { (-$0.count, $0.first ?? "") < (-$1.count, $1.first ?? "") }

        var scores: [String: Score] = [:]
        for (index, group) in groups.enumerated() {
            let paces = fit(group: group, graph: graph, method: method)
            let baseline = median(paces)
            let sources = Set(group.flatMap { support[$0, default: []].map(\.source) }).sorted { String(describing: $0) < String(describing: $1) }
            for (kart, pace) in zip(group, paces) {
                let percent = (expm1(pace - baseline) * 1000).rounded() / 10
                let contexts = support[kart, default: []]
                scores[kart] = Score(group: index + 1, percent: percent == 0 ? 0 : percent,
                                     comparisons: contexts.count, drivers: Set(contexts.map(\.driver)).count, sources: sources)
            }
        }
        return scores
    }

    // Minimize the weighted error between each observed pair and the fitted difference.
    // Ridge shrinkage pulls weakly supported estimates toward the fleet mean. Only the
    // unregularized classic model needs a pinned reference to make the system nonsingular.
    private static func fit(group: [String], graph: [String: [Comparison]], method: Method) -> [Double] {
        let penalty = method == .classic ? 0.0 : 1.5
        let latest = method == .recent ? group.compactMap { graph[$0]?.map(\.day).max() }.max() : nil
        let others = penalty == 0 ? Array(group.dropFirst()) : group
        let index = Dictionary(uniqueKeysWithValues: others.enumerated().map { ($0.element, $0.offset) })
        let size = others.count
        var rows = Array(repeating: Array(repeating: 0.0, count: size + 1), count: size)
        for (i, kart) in others.enumerated() {
            rows[i][i] = penalty
            for edge in graph[kart, default: []] {
                let age = latest.map { $0.timeIntervalSince(edge.day) / 86_400 } ?? 0
                let weight = age == 0 ? edge.weight : edge.weight * exp2(-age / 2)
                rows[i][i] += weight
                rows[i][size] += weight * edge.difference
                if let j = index[edge.other] { rows[i][j] -= weight }
            }
        }
        for i in 0..<size {
            let pivot = rows[i][i]
            for j in i...size { rows[i][j] /= pivot }
            for k in 0..<size where k != i {
                let factor = rows[k][i]
                for j in i...size { rows[k][j] -= factor * rows[i][j] }
            }
        }
        return (penalty == 0 ? [0] : []) + rows.map { $0[size] }
    }

    static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

extension KartPaceAdjustment {
    static func hasSingleTrack(_ samples: [Sample]) -> Bool {
        let tracks = Set(samples.compactMap { sample -> RaceTrack? in
            if case .archive(let reference) = sample.driver { return reference.track }
            return nil
        })
        return tracks.count <= 1
    }

    static func context(for sample: Sample, calendar: Calendar) -> Context? {
        guard sample.time > 0, !sample.kart.isEmpty, !sample.heatID.isEmpty,
              sample.date.timeIntervalSince1970.isFinite else { return nil }
        let driver: Driver
        switch sample.driver {
        case .archive(let ref):
            guard ref.kind == .driver, ref.id > 0 else { return nil }
            driver = sample.driver
        case .activityBox(let id):
            guard let normalized = ActivityBoxPilotIdentity.id(id) else { return nil }
            driver = .activityBox(normalized)
        }
        return Context(driver: driver, day: calendar.startOfDay(for: sample.date),
                       source: sample.source, configuration: sample.configuration?.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func contexts(_ samples: [Sample]) -> [Context: [Sample]] {
        guard hasSingleTrack(samples) else { return [:] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ArchiveTime.moscow
        var matched: [Context: [Sample]] = [:]
        for sample in samples {
            guard let context = context(for: sample, calendar: calendar) else { continue }
            matched[context, default: []].append(sample)
        }
        return matched
    }

    static func runsByKart(_ samples: [Sample], allowAmbiguous: Bool) -> [String: [Sample]] {
        if allowAmbiguous { return Dictionary(grouping: samples, by: \.kart) }
        // A shared driver ID on several karts in a single heat may represent a team or a guest.
        let byHeat = Dictionary(grouping: samples, by: \.heatID)
        let clean = byHeat.values.filter { Set($0.map(\.kart)).count == 1 }.flatMap { $0 }
        return Dictionary(grouping: clean, by: \.kart)
    }
}

extension KartPaceAdjustment {
    /// Observed comparisons only. A negative gap means the selected kart was quicker.
    public struct HeadToHead: Encodable, Sendable {
        public struct Split: Encodable, Sendable {
            public let drivers: Int
            public let gapMS: Int
        }

        public let opponent: String
        public let wins: Int
        public let losses: Int
        public let ties: Int
        public let gapMS: Int
        /// Split by order only when the two sets of heats do not overlap.
        public let earlier: Split?
        public let later: Split?
        public var drivers: Int { wins + losses + ties }
    }

    struct Stint {
        let kart: String
        let pace: Double
        let first: Date
        let last: Date

        init?(_ kart: String, _ runs: [Sample]) {
            guard let first = runs.map(\.date).min(), let last = runs.map(\.date).max() else { return nil }
            let heats = Dictionary(runs.map { ($0.heatID, $0.time) }, uniquingKeysWith: min)
            self.kart = kart
            self.first = first
            self.last = last
            pace = median(heats.values.map(Double.init))
        }
    }

    private struct Match {
        var gaps = [Driver: [Double]]()
        var earlier = [Driver: [Double]]()
        var later = [Driver: [Double]]()

        mutating func record(_ a: Stint, _ b: Stint, driver: Driver) {
            let gap = a.pace - b.pace
            gaps[driver, default: []].append(gap)
            if a.last < b.first { earlier[driver, default: []].append(gap) }
            if b.last < a.first { later[driver, default: []].append(gap) }
        }

        func result(against opponent: String, reversed: Bool) -> HeadToHead {
            let sign = reversed ? -1.0 : 1.0
            func gap(_ values: [Driver: [Double]]) -> Int {
                let ms = (sign * median(values.values.map(median))).rounded()
                return Int(exactly: ms) ?? (ms < 0 ? -Int.max : Int.max)
            }
            func split(_ values: [Driver: [Double]]) -> HeadToHead.Split? {
                guard !values.isEmpty else { return nil }
                return .init(drivers: values.count, gapMS: gap(values))
            }
            let votes = gaps.values.map { (sign * median($0)).rounded() }
            return HeadToHead(opponent: opponent, wins: votes.filter { $0 < 0 }.count,
                              losses: votes.filter { $0 > 0 }.count, ties: votes.filter { $0 == 0 }.count,
                              gapMS: gap(gaps),
                              earlier: split(reversed ? later : earlier), later: split(reversed ? earlier : later))
        }
    }

    /// One vote per provider-scoped driver across matched days. Does not infer indirect pairs.
    public static func headToHead(samples: [Sample]) -> [String: [HeadToHead]] {
        var matches: [String: [String: Match]] = [:]
        for (context, rows) in contexts(samples) {
            let byKart = runsByKart(rows, allowAmbiguous: false)
            guard byKart.count >= 2 else { continue }
            let stints = byKart.compactMap { Stint($0.key, $0.value) }.sorted { $0.kart < $1.kart }
            for (i, a) in stints.enumerated() {
                for b in stints.dropFirst(i + 1) {
                    matches[a.kart, default: [:]][b.kart, default: Match()].record(a, b, driver: context.driver)
                }
            }
        }
        var result = [String: [HeadToHead]]()
        for (kart, rivals) in matches {
            for (other, match) in rivals {
                result[kart, default: []].append(match.result(against: other, reversed: false))
                result[other, default: []].append(match.result(against: kart, reversed: true))
            }
        }
        return result.mapValues { comparisons in
            comparisons.sorted {
                (-$0.drivers, Int($0.opponent) ?? Int.max, $0.opponent) <
                (-$1.drivers, Int($1.opponent) ?? Int.max, $1.opponent)
            }
        }
    }
}
