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

    private struct Context: Hashable {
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
        let tracks = Set(samples.compactMap { sample -> RaceTrack? in
            if case .archive(let reference) = sample.driver { return reference.track }
            return nil
        })
        guard tracks.count <= 1 else { return [:] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ArchiveTime.moscow
        var matched: [Context: [Sample]] = [:]
        for sample in samples {
            guard sample.time > 0, !sample.kart.isEmpty, !sample.heatID.isEmpty,
                  sample.date.timeIntervalSince1970.isFinite else { continue }
            let driver: Driver
            switch sample.driver {
            case .archive(let ref):
                guard ref.kind == .driver, ref.id > 0 else { continue }
                driver = sample.driver
            case .activityBox(let id):
                guard let normalized = ActivityBoxPilotIdentity.id(id) else { continue }
                driver = .activityBox(normalized)
            }
            let context = Context(driver: driver, day: calendar.startOfDay(for: sample.date),
                                  source: sample.source, configuration: sample.configuration?.trimmingCharacters(in: .whitespacesAndNewlines))
            matched[context, default: []].append(sample)
        }
        var graph: [String: [Comparison]] = [:]
        var support: [String: Set<Context>] = [:]
        for (context, samples) in matched {
            // A shared driver ID on several karts in a single heat may represent a team or a guest.
            let byKart: [String: [Sample]]
            if method == .classic {
                byKart = Dictionary(grouping: samples, by: \.kart)
            } else {
                let byHeat = Dictionary(grouping: samples, by: \.heatID)
                let clean = byHeat.values.filter { Set($0.map(\.kart)).count == 1 }.flatMap { $0 }
                byKart = Dictionary(grouping: clean, by: \.kart)
            }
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

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
