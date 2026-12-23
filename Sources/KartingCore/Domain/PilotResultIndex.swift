import Foundation

/// Only race facts are retained. The two sources may be seen in either order.
public struct PilotResultIndex: Codable, Sendable {
    public init() {}

    public struct Result: Codable, Hashable, Sendable {
        public let name: String
        public let date: Date
        public let kart: String
        public let lap: Int
        public let reference: TimingProfileReference?
        public let personID: String?

        public init?(name: String?, date: Date?, kart: String?, lap: Int?, reference: TimingProfileReference? = nil, personID: String? = nil) {
            guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !["", "-", "—", "без имени", "unnamed"].contains(name.lowercased()),
                  let date, let kart = ActivityBoxKartRecord.kartNumber(kart), let lap, lap > 0 else { return nil }
            self.name = name
            self.date = date
            self.kart = kart
            self.lap = lap
            self.reference = reference
            self.personID = ActivityBoxPilotIdentity.id(personID)
        }
    }

    private struct Key: Hashable {
        let alias: String
        let kart: String
        let lap: Int

        init(_ row: Result) {
            alias = row.name.lowercased()
            kart = row.kart
            lap = row.lap
        }
    }

    private var scope: RaceTrack?
    private var archive: [Result] = []
    private var rankings: [Result] = []

    public mutating func add(_ results: [Result], records: [ActivityBoxPilotRanking], on track: RaceTrack) -> Bool {
        // A legacy index is stored per venue and may not yet have a scope field.
        guard (scope ?? archive.first?.reference?.track ?? track) == track else { return false }
        scope = track
        let rows = records.compactMap {
            Result(name: $0.participant, date: $0.recordedAt, kart: $0.kart, lap: $0.lapTime, personID: $0.pilotID)
        }
        let drivers = results.filter { $0.reference?.track == track && $0.reference?.kind == .driver }
        let changed = Self.merge(drivers, into: &archive)
        return Self.merge(rows, into: &rankings) || changed
    }

    private static func merge(_ rows: [Result], into saved: inout [Result]) -> Bool {
        guard !rows.isEmpty else { return false }
        var seen = Set(saved)
        let additions = rows.filter { seen.insert($0).inserted }
        guard !additions.isEmpty else { return false }
        let latest = Array((saved + additions).sorted { $0.date > $1.date }.prefix(1500))
        guard latest != saved else { return false }
        saved = latest
        return true
    }

    public mutating func discardOldestQuarter() {
        if !archive.isEmpty { archive.removeLast(max(1, archive.count / 4)) }
        if !rankings.isEmpty { rankings.removeLast(max(1, rankings.count / 4)) }
    }

    public func candidates(on track: RaceTrack) -> [PilotLink] {
        guard scope == nil || scope == track else { return [] }
        let byResult = Dictionary(grouping: rankings, by: Key.init)
        return archive.compactMap { row in
            guard let reference = row.reference, reference.track == track, let records = byResult[Key(row)] else { return nil }
            let window = ActivityBoxRacePortraits.window(around: row.date)
            let earlier = ActivityBoxRankingTime.earlier(window)
            let matches = records.filter { window.contains($0.date) || earlier.contains($0.date) }
            guard let first = matches.first, let id = first.personID, matches.allSatisfy({ $0.personID == id }) else { return nil }
            return PilotLink(archive: Pilot(reference: reference, name: row.name),
                             activityBox: ActivityBoxFavoritePilot(track: track, id: id, name: first.name))
        }
    }
}
