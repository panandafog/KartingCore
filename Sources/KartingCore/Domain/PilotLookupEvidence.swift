import Foundation

extension PilotLookup {
    // A scheduled slot can precede the actual start. A calendar match is only
    // a hint about which full protocol to read, never an identity on its own.
    public static func calendarMatches(_ candidates: [ActivityBoxPilotRanking],
                                       results: [TimingProfileResult]) -> [Int: ActivityBoxPilotRanking] {
        let groups = candidateHeats(candidates, results: results)
        let all = groups.values.flatMap { $0 }
        guard Set(all.map(\.pilotID)).count == 1, all.first?.pilotID != nil else { return [:] }
        return groups.compactMapValues(\.first)
    }

    static func candidateHeats(_ candidates: [ActivityBoxPilotRanking],
                               results: [TimingProfileResult]) -> [Int: [ActivityBoxPilotRanking]] {
        var groups: [Int: [ActivityBoxPilotRanking]] = [:]
        for record in candidates {
            guard let time = record.lapTime, time > 0, let kart = ActivityBoxKartRecord.kartNumber(record.kart),
                  let stamp = record.recordedAt else { continue }
            let heats = Set(results.compactMap { row -> Int? in
                guard let date = row.date, (-3600...1800).contains(stamp.timeIntervalSince(date)),
                      row.counterpart?.kind == .kart, row.lapTime == time,
                      row.counterpartName == kart || row.counterpart?.id.description == kart else { return nil }
                return row.heat.id
            })
            if heats.count == 1, let id = heats.first { groups[id, default: []].append(record) }
        }
        return groups
    }

    /// Verify the nickname used at the time of each heat, even when the pilot has
    /// since changed it. Check every loaded protocol before publishing any links.
    public func links(for pilots: [Pilot], heats: [HeatDetails], records: [ActivityBoxPilotRanking]) -> [PilotLink] {
        guard !heats.isEmpty, !records.isEmpty else { return [] }
        var invalid = Set<TimingProfileReference>()
        var evidence: [TimingProfileReference: ActivityBoxFavoritePilot] = [:]
        let laps = Set(heats.flatMap(\.drivers).compactMap { ArchiveTime.milliseconds($0.bestLap) })
        for record in Set(records) {
            guard let best = record.lapTime, best > 0, laps.contains(best), let date = record.recordedAt,
                  let name = record.participant, let kart = ActivityBoxKartRecord.kartNumber(record.kart) else { continue }
            let rows = heats.flatMap { heat -> [DriverResult] in
                guard let time = heat.startedAt, (-3600...1800).contains(date.timeIntervalSince(time)) else { return [] }
                return heat.matchingRankingDrivers(alias: name, kart: kart, best: best)
            }
            guard !rows.isEmpty else { continue }
            guard rows.count == 1, let row = rows.first, let ref = row.profile, accepts(ref),
                  let id = ActivityBoxPilotIdentity.id(record.pilotID),
                  ActivityBoxPilotIdentity.id(row.activityBoxPersonID).map({ $0 == id }) ?? true,
                  evidence[ref].map({ $0.id == id }) ?? true else {
                invalid.formUnion(rows.compactMap(\.profile))
                continue
            }
            evidence[ref] = ActivityBoxFavoritePilot(track: track, id: id, name: name)
        }
        let duplicates = Dictionary(grouping: evidence.keys, by: { evidence[$0]?.id }).values.filter { $0.count > 1 }
        for references in duplicates { invalid.formUnion(references) }
        let links = pilots.compactMap { pilot -> PilotLink? in
            guard !invalid.contains(pilot.reference), let person = evidence[pilot.reference] else { return nil }
            return PilotLink(archive: pilot, activityBox: person)
        }
        return PilotLink.confirmed(links, on: track)
    }
}

extension HeatDetails {
    public func matchingRankingDrivers(alias: String, kart: String, best: Int) -> [DriverResult] {
        guard let key = PilotLookup.alias(alias), best > 0, let number = ActivityBoxKartRecord.kartNumber(kart) else { return [] }
        return drivers.filter { driver in
            (PilotLookup.alias(driver.name) == key || PilotLookup.alias(driver.nickname) == key)
                && ActivityBoxKartRecord.kartNumber(driver.kartForBestLap) == number
                && ArchiveTime.milliseconds(driver.bestLap) == best
        }
    }
}
