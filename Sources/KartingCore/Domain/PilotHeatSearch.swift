import Foundation

/// Search further from the start only when the protocol can be checked against a sequence of laps.
public struct PilotHeatSearch: Sendable {
    public struct Candidate: Sendable {
        public let heat: HeatSummary
        public let aligned: Bool
        fileprivate let priority: TimeInterval
    }

    private let start: Date
    private let name: String?
    private let wide: Bool
    public let cursor: Int

    public init(track: RaceTrack, start: Date, name: String? = nil, hasLapSequence: Bool = false) {
        self.start = start
        self.name = name
        wide = hasLapSequence && track.usesActivityBox
        cursor = Int(start.timeIntervalSince1970) + (wide ? 5400 : track == .drive ? 120 : 3600)
    }

    public func candidates(in heats: [HeatSummary]) -> [Candidate] {
        var seen = Set<Int>()
        let rows = heats.compactMap { heat -> Candidate? in
            guard let date = ArchiveTime.date("\(heat.date) \(heat.time)", format: "dd.MM.yyyy HH:mm"),
                  seen.insert(heat.id).inserted else { return nil }
            let distance = abs(date.timeIntervalSince(start))
            let aligned = distance < 60
            let sameName = name?.caseInsensitiveCompare(heat.name) == .orderedSame
            guard aligned || (wide && distance <= (sameName ? 5400 : 1500)) else { return nil }
            return Candidate(heat: heat, aligned: aligned, priority: aligned || sameName ? distance : distance + 5400)
        }
        // Never silently drop a competing heat at the same time.
        guard rows.count(where: \.aligned) <= 4 else { return [] }
        return Array(rows.sorted { $0.priority < $1.priority }.prefix(4))
    }
}
