import Foundation

public struct PrimoMemberProfile: Codable, Sendable {
    public struct Lap: Identifiable, Codable, Sendable {
        public var id: Int { number }
        public let number: Int
        public let milliseconds: Int

        public init(number: Int, milliseconds: Int) {
            self.number = number
            self.milliseconds = milliseconds
        }
    }

    public let nickname: String?
    public let portrait: URL?
    public let skill: String?
    public let skillPoints: String?
    public let distance: String?
    public let lapCount: String?
    public let sessions: String?
    public let races: String?
    public let lastRank: String?
    public let lastBestLap: Int?
    public let lastLaps: [Lap]
    public let historyPageSize: Int?

    public init(nickname: String?, portrait: URL?, skill: String?, skillPoints: String?, distance: String?, lapCount: String?,
                sessions: String?, races: String?, lastRank: String?, lastBestLap: Int?, lastLaps: [Lap], historyPageSize: Int?) {
        self.nickname = nickname
        self.portrait = portrait
        self.skill = skill
        self.skillPoints = skillPoints
        self.distance = distance
        self.lapCount = lapCount
        self.sessions = sessions
        self.races = races
        self.lastRank = lastRank
        self.lastBestLap = lastBestLap
        self.lastLaps = lastLaps
        self.historyPageSize = historyPageSize
    }
}

public struct PrimoMemberCard: Codable, Sendable {
    public let portrait: URL?
    public let qrPayload: String?
}

public struct PrimoPersonalRace: Identifiable, Equatable, Codable, Sendable {
    public let id: String
    public let name: String
    public let date: String?
    public let track: String?
    public let kart: String?
    public let rank: String?
    public let bestLap: String?

    public init(id: String, name: String, date: String?, track: String?, kart: String?, rank: String?, bestLap: String?) {
        self.id = id
        self.name = name
        self.date = date
        self.track = track
        self.kart = kart
        self.rank = rank
        self.bestLap = bestLap
    }
}

public struct PrimoPersonalRacePage: Codable, Sendable {
    public let races: [PrimoPersonalRace]
    public let nextStart: Int?
}

public struct PrimoPersonalStanding: Codable, Sendable {
    public let rank: String?
    public let name: String
    public let kart: String?
    public let bestLap: String?
    public let isMe: Bool
    public let linkedMemberID: String?
}

public extension PrimoCabinet {
    static func parseMemberProfile(_ html: String, memberID: String, own: Bool = true) throws -> PrimoMemberProfile {
        guard let config = ArchiveHTML.firstCapture(#"(?s)\bvar\s+member_config\s*=\s*\{(.*?)\};"#, in: html),
              configValue("member_id", in: config) == memberID else { throw PrimoCabinetError.format }
        guard !own || ArchiveHTML.firstCapture(#"(?m)^\s*own_profile\s*:\s*(true|false)"#, in: config) == "true" else {
            throw PrimoCabinetError.format
        }
        let hasHistory = own && ArchiveHTML.firstCapture(#"(?m)^\s*use_members_results\s*:\s*(true|false)"#, in: config) == "true"
        let pageSize = configValue("count", in: config).flatMap(Int.init).flatMap { (1...100).contains($0) ? $0 : nil }
        if hasHistory, pageSize == nil { throw PrimoCabinetError.format }

        let stats = memberSection("statistics", in: html) ?? ""
        let last = memberSection("last_race", in: html) ?? ""
        let skill = ArchiveHTML.firstCapture(#"(?is)<span\b[^>]*class="skill_name"[^>]*>([^<]*)"#, in: html)
        let race = ArchiveHTML.firstCapture(#"(?m)^\s*last_race\s*:\s*(\{[^\r\n]*?\})"#, in: config)
            .flatMap { try? JSONDecoder().decode(LastRace.self, from: Data($0.utf8)) }

        return .init(
            nickname: Self.text(ArchiveHTML.firstCapture(#"(?is)<h1\b[^>]*class="member_name [^"]*"[^>]*>(.*?)</h1>"#, in: html)),
            portrait: portrait(className: "member_photo", in: html),
            skill: Self.text(skill),
            skillPoints: Self.text(ArchiveHTML.firstCapture(#"(?is)<b class="skill_points">(.*?)</b>"#, in: html)),
            distance: memberStat("distance", in: stats),
            lapCount: memberStat("laps", in: stats),
            sessions: statsTotal("sessions", in: stats),
            races: statsTotal("races", in: stats),
            lastRank: memberStat("rank", in: last),
            lastBestLap: race?.best_time_millisecond,
            lastLaps: race?.lapTimes ?? [],
            historyPageSize: hasHistory ? pageSize : nil
        )
    }

    static func parseMemberHistory(_ response: String) throws -> PrimoPersonalRacePage {
        let html = try memberResponse(response)
        let pattern = #"(?is)<table\b([^>]*class="ranking_table member_results"[^>]*)>"#
        guard let table = ArchiveHTML.firstCapture(pattern, in: html),
              let total = attribute("data-result_number", in: table).flatMap(Int.init), total >= 0 else {
            throw PrimoCabinetError.format
        }
        let races = memberRows(in: html).compactMap { row -> PrimoPersonalRace? in
            guard let id = attribute("data-session_id", in: row.tag), !id.isEmpty,
                  let name = text(cell("race", in: row.content)) else { return nil }
            return .init(id: id, name: name, date: text(cell("date", in: row.content)), track: text(cell("track", in: row.content)),
                         kart: text(cell("kart", in: row.content)), rank: text(cell("rank", in: row.content)),
                         bestLap: text(cell("value", in: row.content)))
        }
        guard total == 0 || !races.isEmpty else { throw PrimoCabinetError.format }
        let last = attribute("data-last_result", in: table).flatMap(Int.init) ?? total
        return PrimoPersonalRacePage(races: races, nextStart: last > 0 && last < total ? last + 1 : nil)
    }

    static func parseMemberStandings(_ response: String, memberID: String) throws -> [PrimoPersonalStanding] {
        let html = try memberResponse(response)
        guard html.contains("class=\"ranking_table\"") else { throw PrimoCabinetError.format }
        return memberRows(in: html).compactMap { row in
            guard let name = text(cell("pseudo", in: row.content)) else { return nil }
            return .init(rank: text(cell("rank", in: row.content)), name: name, kart: text(cell("kart", in: row.content)),
                         bestLap: text(cell("value", in: row.content)), isMe: attribute("data-member_id", in: row.tag) == memberID,
                         linkedMemberID: linkedMemberID(in: row.tag))
        }
    }

    static func parseMemberCard(_ html: String) -> PrimoMemberCard {
        let container = ArchiveHTML.firstCapture(#"(?is)<[^>]+class="[^"]*\bstatus_card__qr\b[^"]*"[^>]*>\s*<canvas\b([^>]*)>"#, in: html)
        let payload = container.flatMap { htmlAttribute("data-code", in: $0) }
            .flatMap { (1...2953).contains($0.utf8.count) && !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? $0 : nil }
        return PrimoMemberCard(portrait: portrait(className: "status_card__photo", in: html), qrPayload: payload)
    }

    static func linkedMemberID(in tag: String, center expectedCenter: String = center) -> String? {
        guard let onclick = htmlAttribute("onclick", in: tag),
              let link = ArchiveHTML.firstCapture(#"^\s*location\.href\s*=\s*['"]([^'"]+)['"]\s*;?\s*$"#, in: onclick),
              let url = URL(string: link, relativeTo: cabinet)?.absoluteURL, isCabinetURL(url), url.path == "/gokarts/member.php",
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              query.first(where: { $0.name == "center" })?.value == expectedCenter,
              let id = query.first(where: { $0.name == "member" })?.value,
              id == htmlAttribute("data-member_id", in: tag), id.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil else { return nil }
        return id
    }

    private static func portrait(className: String, in html: String) -> URL? {
        let pattern = #"(?is)<(?:div|img|span)\b([^>]*class="[^"]*\b\#(className)\b[^"]*"[^>]*)>"#
        guard let tag = ArchiveHTML.firstCapture(pattern, in: html) else { return nil }
        let background = htmlAttribute("style", in: tag)
            .flatMap { ArchiveHTML.firstCapture(#"(?i)url\(\s*['"]?([^'")]+)"#, in: $0) }
        guard let value = htmlAttribute("src", in: tag) ?? background,
              let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: cabinet)?.absoluteURL,
              isCabinetURL(url) else { return nil }
        return url
    }

    static func htmlAttribute(_ name: String, in tag: String) -> String? {
        let pattern = #"(?is)(?:^|\s)\#(name)\s*=\s*(["'])(.*?)\1"#
        guard let match = ArchiveHTML.matches(pattern, in: tag).first,
              let value = ArchiveHTML.group(2, of: match, in: tag) else { return nil }
        return ArchiveHTML.decodedEntities(value)
    }

    private struct LastRace: Decodable {
        let laps: [[Int]]
        let best_time_millisecond: Int?

        var lapTimes: [PrimoMemberProfile.Lap] {
            var seen = Set<Int>()
            return laps.compactMap { lap -> PrimoMemberProfile.Lap? in
                guard lap.count >= 2, lap[0] > 0, lap[1] > 0, seen.insert(lap[0]).inserted else { return nil }
                return .init(number: lap[0], milliseconds: lap[1])
            }.sorted { $0.number < $1.number }
        }
    }

    private static func memberResponse(_ response: String) throws -> String {
        struct Response: Decodable { let html: String }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: Data(response.utf8)) else { throw PrimoCabinetError.format }
        return decoded.html
    }

    private static func memberRows(in html: String) -> [(tag: String, content: String)] {
        ArchiveHTML.matches(#"(?is)<tr\b([^>]*)>(.*?)</tr>"#, in: html).compactMap { match in
            guard let tag = ArchiveHTML.group(1, of: match, in: html),
                  let content = ArchiveHTML.group(2, of: match, in: html) else { return nil }
            return (tag, content)
        }
    }

    private static func memberSection(_ name: String, in html: String) -> String? {
        ArchiveHTML.firstCapture(#"(?is)<section\b[^>]*class="member_section \#(name)"[^>]*>(.*?)</section>"#, in: html)
    }

    private static func memberStat(_ name: String, in html: String) -> String? {
        let pattern = #"(?is)<div\b[^>]*class="stat \#(name)"[^>]*>.*?<span class="stat_value">(.*?)</span>"#
        return text(ArchiveHTML.firstCapture(pattern, in: html))
    }

    private static func statsTotal(_ name: String, in html: String) -> String? {
        let pattern = #"(?is)<div\b[^>]*class="stats_total \#(name)"[^>]*>[^<]*(?:<!--.*?-->[^<]*)?<b>(.*?)</b>"#
        return text(ArchiveHTML.firstCapture(pattern, in: html))
    }

    private static func text(_ html: String?) -> String? {
        let value = html.map(ArchiveHTML.plainText)
        return value?.isEmpty == false ? value : nil
    }
}

public extension PrimoCabinet.Page {
    func uniqueMember(named name: String) -> String? {
        guard memberFound == true else { return nil }
        let matches = rows.filter { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame }
        guard matches.count == 1 else { return nil }
        return matches.first?.linkedMemberID
    }
}

public extension PrimoMemberProfile {
    // Apex omits the session ID from last_race. Never search older races for a similar finish.
    func latestRace(in history: [PrimoPersonalRace]) -> PrimoPersonalRace? {
        guard let race = history.first, let lastRank, !lastRank.isEmpty, let lastBestLap, lastBestLap > 0,
              race.rank == lastRank, ArchiveTime.milliseconds(race.bestLap) == lastBestLap else { return nil }
        return race
    }

    // Kart Center publishes no Apex ID. A search result only supplies a candidate.
    func confirms(_ finish: PilotRaceMatch.Finish) -> Bool {
        guard lastBestLap == finish.bestLap else { return false }
        if let nickname, !nickname.isEmpty,
           nickname.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(finish.name) != .orderedSame {
            return false
        }
        if lastRank.flatMap(Int.init) == finish.position { return true }
        return finish.matchesSequence(lastLaps.map { LapResult(id: $0.number, number: $0.number, time: $0.milliseconds) })
    }
}
