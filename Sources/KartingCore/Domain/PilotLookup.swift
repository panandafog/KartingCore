import Foundation

/// A lookup contains evidence for one venue only. The caller supplies unresolved
/// archive drivers after applying saved links, exclusions and current race data.
public struct PilotLookup: Sendable {
    public enum Scope: String, Sendable, Codable {
        case publicRace, personalRace, profile

        public var archiveReads: Int {
            switch self {
            case .publicRace: 10
            case .personalRace: 18
            case .profile: 24
            }
        }

        public var rankingVisits: Int { self == .publicRace ? 1 : 2 }
        public var maxProofs: Int { self == .profile ? 4 : 10 }
        public var calendarDays: Int { 2 }
    }

    public let track: RaceTrack
    public let start: Date?
    public let scope: Scope

    public init(track: RaceTrack, start: Date?, scope: Scope) {
        self.track = track
        self.start = start
        self.scope = scope
    }

    static func alias(_ name: String?) -> String? {
        guard let key = name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !["", "-", "—", "без имени", "unnamed"].contains(key) else { return nil }
        return key
    }

    func accepts(_ reference: TimingProfileReference) -> Bool {
        track.usesActivityBox && reference.track == track && reference.kind == .driver
    }

    public static func precedingSlots(_ start: Date) -> [ClosedRange<Date>] {
        (1...6).map { slot in
            let from = start.addingTimeInterval(-Double(slot * 900))
            return from...from.addingTimeInterval(900)
        }
    }

    public static func visitWindows(_ start: Date) -> [ClosedRange<Date>] {
        [-3600.0, -1800, 0].map { offset in
            let from = start.addingTimeInterval(offset)
            return from...from.addingTimeInterval(1800)
        }
    }

    /// The public grid has a smaller budget. A nickname is only a reason to look.
    public func targets(_ pilots: [Pilot], records: [ActivityBoxPilotRanking]) -> [Pilot] {
        let names = Set(records.compactMap { $0.pilotID == nil ? nil : Self.alias($0.participant) })
        var seen = Set<TimingProfileReference>()
        var hinted = [Pilot]()
        var others = [Pilot]()
        for pilot in pilots where accepts(pilot.reference) && seen.insert(pilot.reference).inserted {
            if [pilot.name, pilot.nickname].compactMap(Self.alias).contains(where: names.contains) {
                hinted.append(pilot)
            } else if scope != .publicRace {
                others.append(pilot)
            }
        }
        return Array((hinted + others).prefix(scope == .profile ? 1 : scope.archiveReads / 2))
    }

    public func relatedRaces(_ history: [ActivityBoxRaceSummary], targets: [Pilot],
                             excluding raceID: String?) -> [ActivityBoxRaceSummary] {
        guard let start else { return [] }
        let eligible = targets.filter { accepts($0.reference) }
        guard !eligible.isEmpty else { return [] }
        let names = Set(eligible.flatMap { [$0.name, $0.nickname] }.compactMap(Self.alias))
        var seen = Set<String>()
        var candidates: [(race: ActivityBoxRaceSummary, win: Bool, distance: TimeInterval)] = []
        for race in history {
            guard let date = race.startedAt, race.id != raceID else { continue }
            let distance = abs(date.timeIntervalSince(start))
            guard distance >= 60, seen.insert(race.id).inserted else { continue }
            let win = race.winnerPilotID != nil && Self.alias(race.winnerName).map(names.contains) == true
            if win || distance <= 10_800 { candidates.append((race, win, distance)) }
        }
        return candidates.sorted {
            if $0.win != $1.win { return $0.win }
            return $0.distance < $1.distance
        }.prefix(3).map(\.race)
    }

    public static func unlistedDays(in profile: TimingProfile, excluding start: Date?) -> [Date] {
        let current = start.flatMap { ArchiveTime.day(containing: $0)?.lowerBound }
        var seen = Set(profile.results.compactMap(\.date).compactMap { ArchiveTime.day(containing: $0)?.lowerBound })
        let days = profile.activityDays.sorted(by: >).compactMap { date -> Date? in
            guard let day = ArchiveTime.day(containing: date)?.lowerBound, seen.insert(day).inserted else { return nil }
            return day
        }
        return days.filter { $0 != current } + days.filter { $0 == current }
    }

    public typealias Profiles = [TimingProfileReference: TimingProfile]

    public func calendar(_ profiles: Profiles) -> [(Date, Set<TimingProfileReference>)] {
        let current = start.flatMap { ArchiveTime.day(containing: $0)?.lowerBound }
        var days: [Date: Set<TimingProfileReference>] = [:]
        var priority = Set<Date>()
        for (reference, profile) in profiles where accepts(reference) {
            let visits = Self.unlistedDays(in: profile, excluding: start).filter { scope == .profile || $0 != current }.prefix(2)
            if let first = visits.first { priority.insert(first) }
            for day in visits { days[day, default: []].insert(reference) }
        }
        return days.filter { scope == .profile || priority.contains($0.key) }.sorted {
            if $0.key == current { return false }
            if $1.key == current { return true }
            return ($0.value.count, $0.key) > ($1.value.count, $1.key)
        }.map { ($0.key, $0.value) }
    }

    /// If the archive profile is incomplete, a dated leaderboard entry can
    /// still point to a calendar page. Require that page to list the driver.
    public func calendar(_ profiles: Profiles, pilots: [Pilot], records: [ActivityBoxPilotRanking]) -> [(Date, Set<TimingProfileReference>)] {
        let hinted = Set(visits(profiles, records: records).filter(\.hinted).flatMap(\.drivers))
        var days: [Date: Set<TimingProfileReference>] = [:]
        for pilot in pilots where accepts(pilot.reference) && !hinted.contains(pilot.reference) {
            let names = Set([pilot.name, pilot.nickname].compactMap(Self.alias))
            let listed = Set((profiles[pilot.reference]?.results ?? []).compactMap(\.date).compactMap { ArchiveTime.day(containing: $0)?.lowerBound })
            for record in records where record.pilotID != nil {
                guard let name = Self.alias(record.participant), names.contains(name), let stamp = record.recordedAt,
                      let day = ArchiveTime.day(containing: stamp)?.lowerBound, !listed.contains(day) else { continue }
                days[day, default: []].insert(pilot.reference)
            }
        }
        let order = days.keys.sorted { (days[$0]?.count ?? 0, $0) > (days[$1]?.count ?? 0, $1) }
        var dates = order
        for (day, refs) in calendar(profiles.filter { !hinted.contains($0.key) }) {
            if days[day] == nil { dates.append(day) }
            days[day, default: []].formUnion(refs)
        }
        return dates.map { ($0, days[$0] ?? []) }
    }

    public struct Visit: Sendable {
        public let heat: HeatSummary
        public let date: Date
        public fileprivate(set) var drivers: Set<TimingProfileReference>
        public fileprivate(set) var hinted: Bool
    }

    /// Prefer an exact kart/lap hint, then a protocol shared by multiple drivers.
    public func visits(_ profiles: Profiles, records: [ActivityBoxPilotRanking]) -> [Visit] {
        var visits: [Int: Visit] = [:]
        let records = Set(records).filter { $0.participant.flatMap(Self.alias) != nil }
        var invalid = Set<Int>()
        for (reference, profile) in profiles where accepts(reference) {
            let results = profile.results.filter { result in
                guard let date = result.date else { return false }
                return start.map { abs(date.timeIntervalSince($0)) >= 60 } ?? true
            }
            let laps = Set(results.map(\.lapTime))
            let candidates = records.filter { $0.lapTime.map(laps.contains) == true }
            let hints = Self.candidateHeats(Array(candidates), results: results.filter { $0.counterpart?.track == track })
            for result in results {
                guard let date = result.date else { continue }
                let id = result.heat.id
                var visit = visits[id] ?? Visit(heat: result.heat, date: date, drivers: [], hinted: false)
                if visit.date != date { invalid.insert(id) }
                visit.drivers.insert(reference)
                visit.hinted = visit.hinted || hints[id] != nil
                visits[id] = visit
            }
        }
        return visits.values.filter { !invalid.contains($0.heat.id) }.sorted {
            if $0.hinted != $1.hinted { return $0.hinted }
            return ($0.drivers.count, $0.date, $0.heat.id) > ($1.drivers.count, $1.date, $1.heat.id)
        }
    }
}

extension PilotLookup {
    /// The same evidence is reused across the grid. A second ranking request
    /// is unnecessary when every driver from the visit has already been found.
    private func needsRanking(_ visit: Visit, in heat: HeatDetails, resolved: [PilotLink]) -> Bool {
        let missing = visit.drivers.subtracting(resolved.map(\.archive.reference))
        return heat.drivers.contains {
            guard let ref = $0.profile, accepts(ref), missing.contains(ref) else { return false }
            return ActivityBoxKartRecord.kartNumber($0.kartForBestLap) != nil && (ArchiveTime.milliseconds($0.bestLap) ?? 0) > 0
        }
    }
}

extension PilotLookup {
    /// Returns at most one network step. A failed read is still an attempt.
    /// Keep attempts local to a single lookup, never across account changes.
    public enum Step: Sendable {
        case protocolPage(Visit)
        case ranking(Date)
        case finished([PilotLink])
    }

    public func next(for pilots: [Pilot], visits: [Visit], proofs: [Int: HeatDetails],
                     records: [ActivityBoxPilotRanking], attempted: Set<Int>, requested: Set<Date>) -> Step {
        // Check all already-published hints as a batch. Two different historical
        // IDs for a single archive driver must not become a first-response win.
        if attempted.count < scope.maxProofs, let visit = visits.first(where: {
            $0.hinted && !attempted.contains($0.heat.id) && proofs[$0.heat.id] == nil
        }) {
            return .protocolPage(visit)
        }
        let unverified = visits.filter { $0.hinted && proofs[$0.heat.id] == nil }
        let blocked = Set(unverified.flatMap(\.drivers))
        let links = links(for: pilots, heats: Array(proofs.values), records: records).filter { !blocked.contains($0.archive.reference) }
        let missing = Set(pilots.map(\.reference)).subtracting(links.map(\.archive.reference))
        guard !missing.isEmpty else { return .finished(links) }
        for visit in visits where !visit.drivers.isDisjoint(with: missing) {
            if let heat = proofs[visit.heat.id] {
                guard let date = heat.startedAt, !requested.contains(date), requested.count < scope.rankingVisits,
                      needsRanking(visit, in: heat, resolved: links) else { continue }
                return .ranking(date)
            }
            guard !attempted.contains(visit.heat.id), attempted.count < scope.maxProofs,
                  visit.hinted || requested.count < scope.rankingVisits else { continue }
            return .protocolPage(visit)
        }
        return .finished(links)
    }
}
