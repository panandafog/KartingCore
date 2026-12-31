import Foundation

public enum PilotRaceMatch {
    public struct Finish: Hashable, Sendable {
        public let name: String
        public let position: Int
        public let bestLap: Int
        public var kart: String?
        private var sequence: [Int] = []
        public var hasLapSequence: Bool { sequence.count >= 4 }

        public init?(name: String, position: Int?, bestLap: Int?, kart: String? = nil) {
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, !["Без имени", "-", "—", "–"].contains(name), let position, position > 0, let bestLap, bestLap > 0 else {
                return nil
            }
            self.name = name
            self.position = position
            self.bestLap = bestLap
            self.kart = kart
        }

        public init?(_ result: DriverResult) {
            self.init(name: result.name, position: result.position.flatMap(Int.init),
                      bestLap: ArchiveTime.milliseconds(result.bestLap), kart: result.kartForBestLap)
            sequence = Self.lapSequence(result.lapResults)
        }

        private static func lapSequence(_ laps: [LapResult]) -> [Int] {
            var sequence: [Int] = []
            var previous: Int?
            for lap in laps {
                if let previous, let number = lap.number, number <= previous || previous + 1 != number {
                    sequence.append(0)
                }
                previous = lap.number
                sequence.append(lap.countsForRace ? max(0, lap.time ?? 0) : 0)
            }
            return sequence
        }

        // Match consecutive timed laps even when the feeds disagree about the out lap.
        public func matchesLaps(_ result: DriverResult) -> Bool {
            guard result.publishedName != nil, sequence.count >= 4, result.lapResults.count >= 4,
                  ArchiveTime.milliseconds(result.bestLap) == bestLap else { return false }
            if let kart = ActivityBoxKartRecord.kartNumber(kart),
               let other = ActivityBoxKartRecord.kartNumber(result.kartForBestLap), kart != other { return false }
            return matchesSequence(result.lapResults)
        }

        public func matchesSequence(_ laps: [LapResult]) -> Bool {
            guard sequence.count >= 4, laps.count >= 4 else { return false }
            let other = Self.lapSequence(laps)
            let starts = Dictionary(grouping: other.indices, by: { other[$0] })
            for index in 0...(sequence.count - 4) {
                let laps = sequence[index..<(index + 4)]
                guard !laps.contains(0), Set(laps).count == 4 else { continue }
                for start in starts[sequence[index]] ?? [] where start + 4 <= other.count {
                    if laps.elementsEqual(other[start..<(start + 4)]) { return true }
                }
            }
            return false
        }

        public func matches(_ result: DriverResult) -> Bool {
            guard result.position.flatMap(Int.init) == position, ArchiveTime.milliseconds(result.bestLap) == bestLap else { return false }
            if let kart = kart.flatMap(Int.init), let otherKart = result.kartForBestLap.flatMap(Int.init), kart != otherKart { return false }
            return [result.name, result.nickname].compactMap { $0 }.contains {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame
            }
        }
    }

    public static func winner(in details: HeatDetails, named name: String) -> DriverResult? {
        let winners = details.drivers.filter { $0.position == "1" }
        guard winners.count == 1, let winner = winners.first, winner.publishedName != nil else { return nil }
        let names = [winner.name, winner.nickname].compactMap { $0 }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return names.contains { $0.caseInsensitiveCompare(name) == .orderedSame } ? winner : nil
    }

    public static func confirmsIdentity(personal: [ActivityBoxRaceSummary], archive: [TimingProfileResult]) -> Bool {
        let laps = Dictionary(grouping: archive, by: \.lapTime)
        let personalRaces = Dictionary(personal.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values
        let candidates = personalRaces.compactMap { race -> Int? in
            guard let start = race.startedAt, let best = race.personalBestLap, best > 0 else { return nil }
            let heatIDs = Set((laps[best] ?? []).compactMap { result -> Int? in
                guard let date = result.date, abs(date.timeIntervalSince(start)) < 60 else { return nil }
                return result.heat.id
            })
            return heatIDs.count == 1 ? heatIDs.first : nil
        }
        let matchesByHeat = Dictionary(grouping: candidates, by: { $0 })
        return matchesByHeat.values.count { $0.count == 1 } >= 2
    }

    // Resolve the complete set of plausible heats before accepting any one-to-one link.
    public static func resolve(_ finishes: [Int: Finish], in rosters: [[DriverResult]], on track: RaceTrack,
                               alignedStarts: Set<Int>? = nil) -> [Int: DriverResult] {
        var found: [Int: DriverResult] = [:]
        var ambiguous: Set<Int> = []
        // When searching a wider time window, require a lap sequence for unaligned starts.
        for (index, roster) in rosters.enumerated() {
            let aligned = alignedStarts?.contains(index) ?? true
            for (id, finish) in finishes where !ambiguous.contains(id) {
                let matches = roster.filter { (aligned && finish.matches($0)) || finish.matchesLaps($0) }
                guard !matches.isEmpty else { continue }
                guard found[id] == nil, matches.count == 1, let result = matches.first, let reference = result.profile,
                      reference.track == track, reference.kind == .driver else {
                    found[id] = nil
                    ambiguous.insert(id)
                    continue
                }
                found[id] = result
            }
        }
        let counts = Dictionary(grouping: found.values.compactMap(\.profile), by: { $0 })
        return found.filter { _, driver in
            guard let reference = driver.profile else { return false }
            return counts[reference]?.count == 1
        }
    }
}
