import Foundation

public enum PrimoCabinetError: Error { case credentials, expired, format }

public enum PrimoCabinet {
    public struct Option: Identifiable, Codable, Sendable {
        public let id: String
        public let label: String
        public let group: String?
    }

    public struct Filter: Codable, Sendable {
        public let selected: String
        public let options: [Option]
    }

    public struct Ranking: Codable, Sendable {
        public let memberID: String
        public let nickname: String?
        public let track: Filter
        public let kart: Filter
        public let gender: Filter
        public let period: Filter
        public let count: Int
        public let challenge: Int
        public let minAge: Int
        public let maxAge: Int
    }

    public struct Page: Codable, Sendable {
        public struct Row: Identifiable, Equatable, Codable, Sendable {
            public var id: Int { rank }
            public let rank: Int
            public let name: String
            public let time: String
            public let kart: String?
            public let linkedMemberID: String?

            public init(rank: Int, name: String, time: String, kart: String?, linkedMemberID: String?) {
                self.rank = rank
                self.name = name
                self.time = time
                self.kart = kart
                self.linkedMemberID = linkedMemberID
            }
        }

        public let rows: [Row]
        public let total: Int
        public let nextStart: Int?
        public let memberFound: Bool?

        public init(rows: [Row], total: Int, nextStart: Int?, memberFound: Bool?) {
            self.rows = rows
            self.total = total
            self.nextStart = nextStart
            self.memberFound = memberFound
        }
    }

    public struct Selection: Hashable, Codable, Sendable {
        public var track: String
        public var kart: String
        public var gender: String
        public var period: String
        public var search = ""

        public init(_ ranking: Ranking) {
            track = ranking.track.selected
            kart = ranking.kart.selected
            gender = ranking.gender.selected
            period = ranking.period.selected
        }
    }

    private static let origin = "https://www.apex-timing.com"
    public static let center = "51"
    public static let cabinet = URL(string: origin + "/gokarts/")!
    public static let loginURL = URL(string: "login.php?center=" + center, relativeTo: cabinet)!.absoluteURL
    public static let resultsURL = URL(string: "results.php?center=" + center, relativeTo: cabinet)!.absoluteURL
    public static let loginEndpoint = cabinet.appending(path: "functions/request_login.php")
    public static let resultsEndpoint = cabinet.appending(path: "functions/request_results.php")
    public static let dashboard = URL(string: "member_dashboard.php?center=" + center, relativeTo: cabinet)!.absoluteURL
    public static let profileEndpoint = cabinet.appending(path: "functions/request_member_profile.php")

    public static func loginFields(login: String) -> [String: String] {
        ["type": "login", "center_id": center, "pseudo_email": login]
    }

    public static func checkLogin(_ text: String) throws {
        let reply = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        if reply == "ok" { return }
        if reply == "not_log" { throw PrimoCabinetError.expired }
        // A proxy can return an error document with HTTP 200. Only a cabinet
        // rejection should cause clients to discard a remembered login.
        guard let first = reply.first, !"<{[".contains(first), !isGatewayError(reply) else { throw PrimoCabinetError.format }
        throw PrimoCabinetError.credentials
    }

    private static func isGatewayError(_ reply: String) -> Bool {
        let message = reply.lowercased()
        if message.hasPrefix("http/") { return true }
        if let status = Int(message.prefix(while: \.isNumber)), status == 408 || status == 429 || (500...599).contains(status) {
            return true
        }
        return ["bad gateway", "gateway timeout", "service unavailable", "service temporarily unavailable",
                "too many requests", "internal server error"].contains { message.hasPrefix($0) }
    }

    public static func fields(_ selection: Selection, start: Int, config: Ranking) -> [String: String] {
        let gender = selection.gender.components(separatedBy: ";")
        let period = selection.period.components(separatedBy: ";")
        let search = start == 1 ? selection.search : ""
        return [
            "center_id": center, "challenge_id": String(config.challenge), "track_id": selection.track, "kart_id": selection.kart,
            "sex": gender[0], "weight": gender.dropFirst().first ?? "0",
            "period_id": period[0], "period_start": period.dropFirst().first ?? "", "period_end": period.dropFirst(2).first ?? "",
            "age_min": String(config.minAge), "age_max": String(config.maxAge), "start": String(start), "count": String(config.count),
            "search": search
        ]
    }

    public static func isCabinetURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == cabinet.host && (url.port == nil || url.port == 443)
            && url.user == nil && url.password == nil && url.path.hasPrefix("/gokarts/")
    }

    public static func memberURL(_ memberID: String, own: Bool = true) -> URL {
        var parts = URLComponents(url: URL(string: "member.php", relativeTo: cabinet)!.absoluteURL, resolvingAgainstBaseURL: false)!
        parts.queryItems = [.init(name: "center", value: center), .init(name: "member", value: memberID)]
        if own { parts.queryItems?.append(.init(name: "mode", value: "profile")) }
        return parts.url!
    }
}

public extension PrimoCabinet {
    static func parseRanking(_ html: String) throws -> Ranking {
        guard let config = ArchiveHTML.firstCapture(#"(?s)\bvar\s+results_config\s*=\s*\{(.*?)\};"#, in: html) else {
            throw PrimoCabinetError.format
        }
        let member = configValue("member_log_id", in: config)
        guard let member else { throw PrimoCabinetError.format }
        guard !member.isEmpty, member != "0" else { throw PrimoCabinetError.expired }
        guard let count = configValue("count", in: config).flatMap(Int.init), (1...100).contains(count) else {
            throw PrimoCabinetError.format
        }
        let nickname = configValue("member_log_name", in: config).map(ArchiveHTML.plainText)
        return Ranking(memberID: member, nickname: nickname, track: filter("track", defaultID: "0", in: html),
                       kart: filter("kart", defaultID: "0", in: html), gender: filter("gender", defaultID: "0;0", in: html), period: filter("period", defaultID: "0", in: html), count: count,
                       challenge: configValue("challenge_id", in: config).flatMap(Int.init) ?? 0,
                       minAge: configValue("age_min", in: config).flatMap(Int.init) ?? 0,
                       maxAge: configValue("age_max", in: config).flatMap(Int.init) ?? 0)
    }

    static func configValue(_ key: String, in config: String) -> String? {
        let pattern = #"(?m)^\s*"?\#(key)"?\s*:\s*("(?:\\.|[^"\\])*"|-?\d+)\s*,?"#
        guard let value = ArchiveHTML.firstCapture(pattern, in: config) else { return nil }
        if value.hasPrefix("\"") { return try? JSONDecoder().decode(String.self, from: Data(value.utf8)) }
        return value
    }

    static func attribute(_ name: String, in tag: String) -> String? {
        ArchiveHTML.firstCapture(#"(?:^|\s)\#(name)\s*=\s*"([^"]*)""#, in: tag)
    }

    private static func filter(_ name: String, defaultID: String, in html: String) -> Filter {
        let pattern = #"(?is)<div\b[^>]*\sid="filter_\#(name)"[^>]*>(.*?)</div>"#
        guard let section = ArchiveHTML.firstCapture(pattern, in: html) else { return Filter(selected: defaultID, options: []) }
        let itemPattern = #"(?is)<li\b([^>]*)>\s*(.*?)(?=</li>|<li\b)"#
        var seen = Set<String>()
        var groups: [String: String] = [:]
        var selected: String?
        let options = ArchiveHTML.matches(itemPattern, in: section).compactMap { match -> Option? in
            guard let tag = ArchiveHTML.group(1, of: match, in: section), let id = attribute("data-value", in: tag),
                  let content = ArchiveHTML.group(2, of: match, in: section),
                  ArchiveHTML.matches(#"(?i)(?:^|\s)(?:disabled|data-hidden|data-unactive)(?=[\s=]|$)"#, in: tag).isEmpty else { return nil }
            let label = ArchiveHTML.plainText(content)
            guard !label.isEmpty else { return nil }
            if let group = attribute("data-parent_group", in: tag) {
                groups[group] = label
                return nil
            }
            guard seen.insert(id).inserted else { return nil }
            if attribute("data-selected", in: tag) == "1" { selected = id }
            let groupID = id.contains(";") ? id.components(separatedBy: ";").first : nil
            return Option(id: id, label: label, group: groupID.flatMap { groups[$0] })
        }
        return Filter(selected: selected ?? (options.contains { $0.id == defaultID } ? defaultID : options.first?.id ?? defaultID),
                      options: options)
    }

    static func parsePage(_ data: Data, searched: Bool) throws -> Page {
        struct Response: Decodable {
            let html: String
            let member_found: Bool?
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data),
              let table = ArchiveHTML.firstCapture(#"(?is)<table\b([^>]*\bclass="ranking_table"[^>]*)>"#, in: response.html),
              let total = attribute("data-result_number", in: table).flatMap(Int.init), total >= 0 else { throw PrimoCabinetError.format }
        let rows = ArchiveHTML.matches(#"(?is)<tr\b([^>]*)>(.*?)</tr>"#, in: response.html).compactMap { match -> Page.Row? in
            guard let tag = ArchiveHTML.group(1, of: match, in: response.html),
                  let html = ArchiveHTML.group(2, of: match, in: response.html),
                  let rank = cell("rank", in: html).map(ArchiveHTML.plainText).flatMap(Int.init), rank > 0,
                  let name = cell("pseudo", in: html).map(ArchiveHTML.plainText), !name.isEmpty,
                  let time = cell("value", in: html).map(ArchiveHTML.plainText), !time.isEmpty else { return nil }
            let kart = cell("kart", in: html).map(ArchiveHTML.plainText).flatMap { $0.isEmpty ? nil : $0 }
            return Page.Row(rank: rank, name: name, time: time, kart: kart, linkedMemberID: linkedMemberID(in: tag))
        }
        guard total == 0 || !rows.isEmpty else { throw PrimoCabinetError.format }
        let last = attribute("data-last_rank", in: table).flatMap(Int.init) ?? rows.last?.rank ?? 0
        return Page(rows: rows, total: total, nextStart: last > 0 && last < total ? last + 1 : nil,
                    memberFound: searched ? response.member_found : nil)
    }

    static func cell(_ name: String, in html: String) -> String? {
        ArchiveHTML.firstCapture(#"(?is)<td\b[^>]*\bclass="\#(name)"[^>]*>(.*?)</td>"#, in: html)
    }
}
