import Foundation

public struct ActivityBoxRacePortraits: Sendable {
    private struct LapKey: Hashable {
        let alias: String
        let bestLap: Int

        init?(name: String?, bestLap: Int?) {
            guard let alias = PilotLookup.alias(name),
                  let bestLap, bestLap > 0 else { return nil }
            self.alias = alias
            self.bestLap = bestLap
        }
    }

    private struct ResultKey: Hashable {
        let lap: LapKey
        let kart: String?
    }

    private struct Candidate: Hashable {
        let date: Date
        let kart: String?
        let id: String?
    }

    public let track: RaceTrack
    public let startedAt: Date
    private let matches: [ResultKey: [String?]]

    public init(track: RaceTrack, startedAt: Date, records: [ActivityBoxPilotRanking], windows: [ClosedRange<Date>]? = nil,
         finishes: [PilotRaceMatch.Finish] = []) {
        self.track = track
        self.startedAt = startedAt
        let windows = windows ?? [Self.window(around: startedAt)]
        let roster = finishes.compactMap { finish -> ResultKey? in
            guard let lap = LapKey(name: finish.name, bestLap: finish.bestLap) else { return nil }
            return ResultKey(lap: lap, kart: ActivityBoxKartRecord.kartNumber(finish.kart))
        }
        var index: [ResultKey: [String?]] = [:]
        var candidates: [LapKey: Set<Candidate>] = [:]
        for record in records {
            guard let date = record.recordedAt, let lap = LapKey(name: record.participant, bestLap: record.lapTime) else { continue }
            let kart = ActivityBoxKartRecord.kartNumber(record.kart)
            let inWindow = windows.contains { $0.contains(date) }
            if inWindow, let kart {
                index[ResultKey(lap: lap, kart: kart), default: []].append(record.pilotID)
            }
            if inWindow || (-3600...1800).contains(date.timeIntervalSince(startedAt)) {
                candidates[lap, default: []].insert(Candidate(date: date, kart: kart, id: record.pilotID))
            }
        }
        Self.addCorroboratedMatches(roster: roster, candidates: candidates, to: &index)
        // An identical finish cannot distinguish two drivers in the same grid.
        for (key, rows) in Dictionary(grouping: roster, by: { $0 }) where rows.count > 1 {
            index[key] = nil
        }
        matches = index
    }

    // Rankings can carry the scheduled time. Require multiple independent results in that exact slot.
    private static func addCorroboratedMatches(roster: [ResultKey], candidates: [LapKey: Set<Candidate>],
                                               to index: inout [ResultKey: [String?]]) {
        var slots: [Date: [ResultKey: Candidate]] = [:]
        for (lap, results) in Dictionary(grouping: roster, by: \.lap) {
            guard results.count == 1, let result = results.first, let options = candidates[lap] else { continue }
            let compatible = options.filter { result.kart == nil || result.kart == $0.kart }
            guard compatible.count == 1, let record = compatible.first, record.kart != nil, record.id != nil else { continue }
            slots[record.date, default: [:]][result] = record
        }
        for group in slots.values {
            guard group.count >= 2, Set(group.keys.map(\.lap.alias)).count >= 2,
                  Set(group.values.map(\.kart)).count == group.count,
                  Set(group.values.map(\.id)).count == group.count else { continue }
            for (key, candidate) in group { index[key, default: []].append(candidate.id) }
        }
    }

    public static func window(around start: Date) -> ClosedRange<Date> {
        start.addingTimeInterval(-60)...start.addingTimeInterval(60)
    }

    public func pilot(name: String, kart: String?, bestLap: Int?) -> ActivityBoxFavoritePilot? {
        pilot(name: name, nickname: nil, kart: kart, bestLap: bestLap)
    }

    public func pilot(name: String, nickname: String?, kart: String?, bestLap: Int?) -> ActivityBoxFavoritePilot? {
        let keys = Set([name, nickname].compactMap { LapKey(name: $0, bestLap: bestLap) })
        let candidates = keys.flatMap { matches[ResultKey(lap: $0, kart: ActivityBoxKartRecord.kartNumber(kart))] ?? [] }
        guard let id = candidates.first ?? nil, candidates.allSatisfy({ $0 == id }) else { return nil }
        return ActivityBoxFavoritePilot(track: track, id: id, name: name)
    }
}

public enum ActivityBoxRankingTime {
    private static let earlierOffset: TimeInterval = -3600

    public static func raceWindows(start: Date, end: Date) -> [ClosedRange<Date>] {
        let window = start.addingTimeInterval(-120)...max(start, end).addingTimeInterval(120)
        return [window, earlier(window)]
    }

    public static func earlier(_ window: ClosedRange<Date>) -> ClosedRange<Date> {
        window.lowerBound.addingTimeInterval(earlierOffset)...window.upperBound.addingTimeInterval(earlierOffset)
    }

    public static func matches(recordedAt: Date, startedAt: Date) -> Bool {
        let offset = recordedAt.timeIntervalSince(startedAt)
        return (-60...30 * 60).contains(offset) || abs(offset - earlierOffset) <= 120
    }
}
