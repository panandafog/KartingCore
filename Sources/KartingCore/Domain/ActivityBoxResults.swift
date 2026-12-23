import Foundation

public enum ActivityBoxPilotIdentity {
    public static func id(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, !value.allSatisfy({ $0 == "0" || $0 == "-" }) else { return nil }
        return UUID(uuidString: value)?.uuidString.lowercased() ?? value
    }

    public struct PersonID: Decodable, Hashable, Sendable {
        public let value: String?

        public init(_ raw: String?) { value = ActivityBoxPilotIdentity.id(raw) }

        public init(from decoder: any Decoder) throws {
            let field = try decoder.singleValueContainer()
            let raw = (try? field.decode(String.self)) ?? (try? field.decode(UInt64.self)).map(String.init)
            value = ActivityBoxPilotIdentity.id(raw)
        }
    }
}

public struct ActivityBoxRaceSummary: Decodable, Identifiable, Sendable {
    public let id: String
    public let name: String?
    public let date: String?
    public let bestTime: String?
    public let bestTimeMs: String?
    public let finishPosition: Int?
    public let winner: String?
    public let winnerPersonID: ActivityBoxPilotIdentity.PersonID?

    public init(id: String, name: String?, date: String?, bestTime: String?, bestTimeMs: String?,
                finishPosition: Int?, winner: String?, winnerPersonID: ActivityBoxPilotIdentity.PersonID?) {
        self.id = id
        self.name = name
        self.date = date
        self.bestTime = bestTime
        self.bestTimeMs = bestTimeMs
        self.finishPosition = finishPosition
        self.winner = winner
        self.winnerPersonID = winnerPersonID
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, date, bestTime, bestTimeMs, finishPosition, winner
        case winnerPersonID = "winnerPersonId"
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        name = try fields.decodeIfPresent(String.self, forKey: .name)
        date = try fields.decodeIfPresent(String.self, forKey: .date)
        bestTime = try fields.decodeIfPresent(String.self, forKey: .bestTime)
        bestTimeMs = (try? fields.decode(String.self, forKey: .bestTimeMs)) ??
            (try? fields.decode(Int.self, forKey: .bestTimeMs)).map(String.init)
        finishPosition = try fields.decodeIfPresent(Int.self, forKey: .finishPosition)
        winner = try fields.decodeIfPresent(String.self, forKey: .winner)
        winnerPersonID = try fields.decodeIfPresent(ActivityBoxPilotIdentity.PersonID.self, forKey: .winnerPersonID)
    }

    public var displayName: String {
        guard let name, !name.isEmpty else { return archiveText("Заезд") }
        return name
    }

    public var startedAt: Date? { ActivityBoxDate.parse(date) }

    public var winnerName: String? {
        guard let winner = winner?.trimmingCharacters(in: .whitespacesAndNewlines),
              !winner.isEmpty, winner != "-" else { return nil }
        return winner
    }

    public var winnerPilotID: String? { winnerPersonID?.value }

    public var personalBestTime: String? { personalBestLap.map(ArchiveTime.formatted) }

    public var personalBestLap: Int? {
        if let bestTimeMs, let milliseconds = Int(bestTimeMs), milliseconds > 0 {
            return milliseconds
        }
        return ArchiveTime.milliseconds(bestTime)
    }

    public var personalLapTrendPoint: LapTrendPoint? {
        guard let date = startedAt, let milliseconds = personalBestLap, milliseconds > 0 else { return nil }
        return LapTrendPoint(id: id, title: displayName, date: date, milliseconds: milliseconds)
    }

    public func personalDriver(in details: HeatDetails) -> Int? {
        guard let finishPosition, finishPosition > 0, let personalBestLap else { return nil }
        let matches = details.drivers.filter {
            $0.position == String(finishPosition) && ArchiveTime.milliseconds($0.bestLap) == personalBestLap
        }
        return matches.count == 1 ? matches.first?.id : nil
    }

    public static func decodeList(_ data: Data) throws -> [Self] {
        var seen: Set<String> = []
        return try JSONDecoder().decode([Self].self, from: data)
            .filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
    }
}

public enum ActivityBoxDate {
    public static func parse(_ date: String?) -> Date? {
        guard let date, date.count >= 10, !date.hasPrefix("0001-") else { return nil }
        if date.count == 10 { return ArchiveTime.date(date, format: "yyyy-MM-dd") }
        guard date.count >= 19 else { return nil }
        let suffix = date.dropFirst(19)
        if suffix.contains("+") || suffix.contains("-") || suffix.hasSuffix("Z") {
            return (try? Date(date, strategy: .iso8601.time(includingFractionalSeconds: true))) ??
                (try? Date(date, strategy: .iso8601))
        }
        return ArchiveTime.date(String(date.prefix(19)), format: "yyyy-MM-dd'T'HH:mm:ss")
    }
}

public struct ActivityBoxPilotRanking: Decodable, Hashable, Sendable {
    public let position: Int
    public let participant: String?
    public let profileID: ActivityBoxPilotIdentity.PersonID?
    public let kart: String?
    public let date: String?
    public let score: String?

    public init(position: Int, participant: String?, profileID: ActivityBoxPilotIdentity.PersonID?,
                kart: String?, date: String?, score: String?) {
        self.position = position
        self.participant = participant
        self.profileID = profileID
        self.kart = kart
        self.date = date
        self.score = score
    }

    private enum CodingKeys: String, CodingKey {
        case position, participant, kart, date, score
        case profileID = "personId"
    }

    public var displayName: String {
        guard let participant, !participant.isEmpty else { return archiveText("Без имени") }
        return participant
    }

    public var lapTime: Int? { ArchiveTime.milliseconds(score) }
    public var recordedAt: Date? { ActivityBoxDate.parse(date) }
    public var personId: String? { profileID?.value }
    public var pilotID: String? { profileID?.value }
}

public struct ActivityBoxKartRecord: Identifiable, Sendable {
    public let id: String
    public let bestLap: Int
    public let recordCount: Int

    public init(id: String, bestLap: Int, recordCount: Int) {
        self.id = id
        self.bestLap = bestLap
        self.recordCount = recordCount
    }

    public static func group(_ ranking: [ActivityBoxPilotRanking]) -> [Self] {
        let laps: [(kart: String, time: Int)] = ranking.compactMap { record in
            guard let kart = kartNumber(record.kart), let time = record.lapTime else { return nil }
            return (kart, time)
        }
        return Dictionary(grouping: laps, by: \.kart).compactMap { kart, entries in
            guard let best = entries.map(\.time).min() else { return nil }
            return Self(id: kart, bestLap: best, recordCount: entries.count)
        }.sorted { ($0.bestLap, $0.id) < ($1.bestLap, $1.id) }
    }

    public static func kartNumber(_ raw: String?) -> String? {
        guard let number = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !number.isEmpty, number != "-", number != "0" else { return nil }
        return number
    }
}

public struct ActivityBoxProtocolPilot: Hashable, Sendable {
    public let name: String
    public let personID: String?
    public var finish: PilotRaceMatch.Finish?

    public init(name: String, personID: String?, finish: PilotRaceMatch.Finish? = nil) {
        self.name = name
        self.personID = personID
        self.finish = finish
    }
}
