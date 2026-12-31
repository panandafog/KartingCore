import Foundation

/// Public heat IDs and Apex session IDs belong to different namespaces.
public struct PrimoArchiveIdentity: Codable, Sendable {
    public struct Row: Codable, Sendable {
        public let name: String
        public let position: String?
        public let bestLap: String?
        public let kart: String?

        public init(_ driver: DriverResult) {
            name = driver.name
            position = driver.position
            bestLap = driver.bestLap
            kart = driver.kart
        }

        private var driver: DriverResult {
            DriverResult(id: 0, position: position, name: name, kart: kart, laps: nil, bestLap: bestLap)
        }

        fileprivate var finish: PilotRaceMatch.Finish? { .init(driver) }

        public func confirmed(by profile: PrimoMemberProfile, laps: [Int]) -> Bool {
            var result = driver
            result.lapResults = laps.enumerated().map {
                LapResult(id: $0.offset + 1, number: $0.offset + 1, time: $0.element)
            }
            guard let finish = PilotRaceMatch.Finish(result) else { return false }
            return profile.confirms(finish)
        }
    }

    public let id: Int
    public let start: Int
    public let rows: [Row]

    public init(_ session: PrimoArchiveParser.Session) {
        id = session.heat.id
        start = Int(session.start.timeIntervalSince1970)
        rows = session.drivers.compactMap { $0.publishedName == nil ? nil : Row($0) }
    }

    /// The mobile chart may use a class rank and a different clock. Only use it to
    /// shortlist sessions. The web classification must then confirm the driver's finish.
    public static func candidates(heats: [Self], nickname: String, progress: [PrimoProgressSeries.Point]) -> [Int: String] {
        let byLap = Dictionary(grouping: progress, by: \.milliseconds)
        var pairs: [Int: String] = [:]
        for heat in heats {
            let mine = heat.rows.filter { sameName($0.name, nickname) }
            guard mine.count == 1, let lap = mine.first?.finish?.bestLap else { continue }
            let ids = Set(byLap[lap, default: []].compactMap { point -> String? in
                guard let date = point.startedAt, abs(date.timeIntervalSince1970 - Double(heat.start)) <= 7200 else { return nil }
                return point.id
            })
            if ids.count == 1 { pairs[heat.id] = ids.first }
        }
        let occurrences = Dictionary(grouping: pairs.values, by: { $0 })
        return pairs.filter { occurrences[$0.value]?.count == 1 }
    }

    /// The result is keyed by unique public position and contains only published links.
    public func members(owner: String, standings: [PrimoPersonalStanding]) -> [String: String] {
        guard standings.filter(\.isMe).count == 1 else { return [:] }
        var members: [String: String] = [:]
        var matches = 0
        for row in rows {
            guard let finish = row.finish, let rank = row.position,
                  rows.filter({ $0.position == rank }).count == 1 else { continue }
            let candidates = standings.filter { $0.rank == rank }
            guard candidates.count == 1, let entry = candidates.first,
                  sameName(entry.name, finish.name), ArchiveTime.milliseconds(entry.bestLap) == finish.bestLap else { continue }
            if let a = row.kart.flatMap(Int.init), let b = entry.kart.flatMap(Int.init), a != b { continue }
            matches += 1
            if entry.isMe && entry.linkedMemberID == nil {
                if !standings.contains(where: { $0.linkedMemberID == owner }) { members[rank] = owner }
                continue
            }
            guard let id = entry.linkedMemberID, entry.isMe == (id == owner),
                  standings.filter({ $0.linkedMemberID == id }).count == 1 else { continue }
            members[rank] = id
        }
        guard members.values.contains(owner), matches >= min(2, max(rows.count, standings.count)) else { return [:] }
        return members
    }
}

private func sameName(_ first: String, _ second: String) -> Bool {
    first.trimmingCharacters(in: .whitespacesAndNewlines)
        .caseInsensitiveCompare(second.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
}
