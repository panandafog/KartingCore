import Foundation

public enum ActivityBoxRaceParser {
    public static func details(_ summary: ActivityBoxRaceSummary, results: Data, laps: Data?, includeBestLapGaps: Bool = false,
                        history: Data? = nil) throws -> HeatDetails {
        let decoder = JSONDecoder()
        let participants = try mergedParticipants(in: results, history: history, raceID: summary.id)
        let allLaps = laps.flatMap { try? decoder.decode([Lap].self, from: $0) }
        let lapsByDriver = Dictionary(grouping: allLaps ?? [], by: \.participantId)
        let usesPoints = participants.contains { ($0.totalPoints ?? 0) != 0 }
        var seen: Set<String> = []
        let unique = participants.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }.sorted {
            ($0.position ?? Int.max, $0.id) < ($1.position ?? Int.max, $1.id)
        }
        let winners = unique.filter { $0.position == 1 }
        let winner = winners.first?.displayName ?? summary.winnerName
        let winnerParticipantID: String? = if winners.count == 1, let winnerName = summary.winnerName,
                                              let alias = winners.first?.displayName,
                                              alias.trimmingCharacters(in: .whitespacesAndNewlines)
                                                .caseInsensitiveCompare(winnerName) == .orderedSame {
            winners.first?.id
        } else {
            nil
        }
        let drivers = unique.enumerated().map { index, participant in
            var result = driver(participant, id: index, laps: lapsByDriver[participant.id] ?? [], usesPoints: usesPoints)
            let winnerID = participant.id == winnerParticipantID ? summary.winnerPilotID : nil
            result.activityBoxPersonID = participant.personId?.value ?? winnerID ?? participant.supplementalID
            return result
        }
        let highlights = winner.map { [ResultFact(label: "Победитель", value: $0)] } ?? []
        return HeatDetails(title: summary.displayName, startedAt: summary.startedAt,
                           highlights: highlights, lapDataUnavailable: allLaps == nil,
                           drivers: includeBestLapGaps ? withBestLapGaps(drivers) : drivers)
    }

    public static func hasParticipants(_ data: Data) -> Bool {
        (try? participants(in: data, decoder: JSONDecoder()))?.isEmpty == false
    }

    public static func roster(in data: Data, history: Data? = nil, raceID: String? = nil) throws -> [ActivityBoxProtocolPilot] {
        try roster(from: mergedParticipants(in: data, history: history, raceID: raceID))
    }

    public static func historyRoster(in data: Data, raceID: String) -> [ActivityBoxProtocolPilot]? {
        guard let details = try? JSONDecoder().decode(HistoryDetails.self, from: data),
              details.id == nil || details.id == raceID else { return nil }
        return roster(from: details.participants)
    }

    private static func roster(from participants: [Participant]) -> [ActivityBoxProtocolPilot] {
        participants.compactMap { participant in
            guard let name = participant.displayName else { return nil }
            return ActivityBoxProtocolPilot(
                name: name, personID: participant.personId?.value ?? participant.supplementalID,
                finish: .init(name: name, position: participant.position, bestLap: participant.bestTime)
            )
        }
    }

    // Session rows own the results. History can also list entrants who never recorded a lap.
    private static func mergedParticipants(in data: Data, history: Data?, raceID: String?) throws -> [Participant] {
        let decoder = JSONDecoder()
        var primary = try participants(in: data, decoder: decoder)
        guard let history, let raceID, let details = try? decoder.decode(HistoryDetails.self, from: history),
              details.id == nil || details.id == raceID else { return primary }
        let primaryByID = Dictionary(grouping: primary.indices, by: { primary[$0].id })
        let byID = Dictionary(grouping: details.participants, by: \.id)
        for candidate in details.participants {
            let id = candidate.id
            guard !id.isEmpty, byID[id]?.count == 1 else { continue }
            guard let indices = primaryByID[id] else {
                primary.append(candidate)
                continue
            }
            guard indices.count == 1, let index = indices.first, primary[index].personId?.value == nil,
                  let alias = primary[index].displayName, let other = candidate.displayName,
                  alias.caseInsensitiveCompare(other) == .orderedSame else { continue }
            if let position = primary[index].position, let other = candidate.position, position != other { continue }
            primary[index].supplementalID = candidate.personId?.value
        }
        return primary
    }

    public static func probeParticipants(in data: Data) -> [Participant]? {
        let decoder = JSONDecoder()
        if let rows = try? participants(in: data, decoder: decoder) { return rows }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        for key in ["drivers", "results", "items", "data"] {
            if let roster = object[key] as? [[String: Any]],
               let encoded = try? JSONSerialization.data(withJSONObject: roster),
               let rows = try? decoder.decode([Participant].self, from: encoded) { return rows }
        }
        return nil
    }

    private static func participants(in data: Data, decoder: JSONDecoder) throws -> [Participant] {
        if let results = try? decoder.decode([Participant].self, from: data) { return results }
        return try decoder.decode(HistoryDetails.self, from: data).participants
    }

    private static func withBestLapGaps(_ drivers: [DriverResult]) -> [DriverResult] {
        guard let fastest = drivers.compactMap({ ArchiveTime.milliseconds($0.bestLap) }).min() else { return drivers }
        return drivers.map { driver in
            guard let time = ArchiveTime.milliseconds(driver.bestLap), time > fastest else { return driver }
            var result = driver
            result.facts.append(ResultFact(label: "До лучшего круга заезда", value: "+\(ArchiveTime.formatted(time - fastest))"))
            return result
        }
    }

    private static func driver(_ participant: Participant, id: Int, laps: [Lap], usesPoints: Bool) -> DriverResult {
        let ordered = laps.sorted { $0.lapNumber < $1.lapNumber }
        let valid = ordered.filter(\.isTimed)
        let best = valid.min { $0.time < $1.time }
        let bestTime = best?.time ?? participant.bestTime
        let kartLaps = valid.isEmpty ? ordered : valid
        let karts = Set(kartLaps.compactMap { ActivityBoxKartRecord.kartNumber($0.kartNumber) })
        let bestLapKarts = Set(valid.filter { $0.time == bestTime }.compactMap { ActivityBoxKartRecord.kartNumber($0.kartNumber) })
        var result = DriverResult(id: id, position: positivePosition(participant.position),
                                  name: participant.displayName ?? "Без имени", kart: karts.count == 1 ? karts.first : nil,
                                  laps: valid.isEmpty ? nil : valid.count, bestLap: bestTime.map(ArchiveTime.formatted))
        result.bestLapNumber = best?.lapNumber
        result.bestLapKart = bestLapKarts.count == 1 ? bestLapKarts.first : nil
        result.facts = facts(for: participant, validLaps: valid, usesPoints: usesPoints)
        result.lapResults = ordered.enumerated().map { index, lap in
            LapResult(id: index, number: lap.lapNumber >= 0 ? lap.lapNumber : nil,
                      time: lap.time > 0 ? lap.time : nil, position: positivePosition(lap.position),
                      recordedAt: ActivityBoxDate.parse(lap.startTime), labels: lap.labels,
                      isPaceLap: lap.isTimed, countsForRace: lap.isTimed)
        }
        return result
    }

    private static func facts(for participant: Participant, validLaps: [Lap], usesPoints: Bool) -> [ResultFact] {
        var facts: [ResultFact] = []
        if usesPoints, let points = participant.totalPoints {
            facts.append(ResultFact(label: "Очки", value: String(points)))
        }
        if validLaps.count > 1 {
            let times = validLaps.map(\.time)
            let average = times.reduce(0.0) { $0 + Double($1) } / Double(times.count)
            if let time = Int(exactly: average.rounded()) {
                facts.append(ResultFact(label: "Средний круг", value: ArchiveTime.formatted(time)))
            }
            if let slowest = times.max() {
                facts.append(ResultFact(label: "Самый медленный круг", value: ArchiveTime.formatted(slowest)))
            }
        }
        return facts
    }

    public static func positivePosition(_ position: Int?) -> String? {
        position.flatMap { $0 > 0 ? String($0) : nil }
    }

    public struct Participant: Decodable {
        private enum CodingKeys: String, CodingKey {
            case id, personId, ivId, personID, PersonId, alias, name, position, totalPoints, scoreDefault, score
        }

        var supplementalID: String?
        public let id: String
        let personId: ActivityBoxPilotIdentity.PersonID?
        public let ivId: ActivityBoxPilotIdentity.PersonID?
        let personID: ActivityBoxPilotIdentity.PersonID?
        let PersonId: ActivityBoxPilotIdentity.PersonID?

        public var probePersonID: String? { personId?.value ?? personID?.value ?? PersonId?.value }
        let alias: String?
        let name: String?
        public let position: Int?
        let totalPoints: Int?
        let scoreDefault: Int?
        let score: String?

        public var displayName: String? {
            [alias, name].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty && $0 != "-" && $0 != "—" }
        }

        public var bestTime: Int? {
            guard let time = ArchiveTime.milliseconds(score), time == scoreDefault else { return nil }
            return time
        }
    }

    private struct HistoryDetails: Decodable {
        public let id: String?
        let participants: [Participant]
    }

    private struct Lap: Decodable {
        let participantId: String
        let lapNumber: Int
        let time: Int
        let position: Int?
        let kartNumber: String?
        let points: Int?
        let startTime: String?

        var isTimed: Bool { lapNumber > 0 && time > 0 }

        var labels: [String] {
            [kartNumber.map { archiveText("Карт №\($0)") },
             points.flatMap { $0 == 0 ? nil : archiveText("Очки: \($0)") }].compactMap { $0 }
        }

        enum CodingKeys: String, CodingKey {
            case participantId, lapNumber, position, kartNumber, points, startTime
            case time = "LapTimeMs"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            participantId = try values.decode(String.self, forKey: .participantId)
            lapNumber = try values.decode(Int.self, forKey: .lapNumber)
            time = try values.decodeIfPresent(Int.self, forKey: .time) ?? 0
            position = try values.decodeIfPresent(Int.self, forKey: .position)
            points = try values.decodeIfPresent(Int.self, forKey: .points)
            startTime = try values.decodeIfPresent(String.self, forKey: .startTime)
            kartNumber = (try? values.decode(String.self, forKey: .kartNumber)) ??
                (try? values.decode(Int.self, forKey: .kartNumber)).map(String.init)
        }
    }
}
