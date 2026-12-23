import Foundation

public struct PrimoPersonalLapDriver: Identifiable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let rank: String?
    public let bestLap: String?
    public let memberID: String?
    public let resultID: String?

    public var canLoadLaps: Bool { resultID != nil || memberID != nil }
}

public struct PrimoProgressSeries: Identifiable, Encodable, Sendable {
    public struct Point: Identifiable, Encodable, Sendable {
        public let id: String
        public let startedAt: Date?
        public let date: String?
        public let race: String?
        public let rank: String?
        public let milliseconds: Int
    }

    public var id: String { "\(trackID)/\(kartID)" }
    public let trackID: String
    public let trackName: String?
    public let kartID: String
    public let kartName: String?
    public let points: [Point]
}

public extension PrimoCabinet {
    static let mobileBase = URL(string: "https://app.primokarting.ru/gokarts/")!
    static let mobileLogin = URL(string: "app/login.php?center=" + center, relativeTo: mobileBase)!.absoluteURL
    static let mobileLoginEndpoint = mobileBase.appending(path: "functions/request_login.php")
    static let mobileProgress = mobileBase.appending(path: "functions/request_app_member_evolution.php")
    static let mobileHistoryPage = URL(string: "app/member_results.php?center=" + center, relativeTo: mobileBase)!.absoluteURL
    static let mobileHistoryEndpoint = mobileBase.appending(path: "functions/request_app_member_results.php")

    static func mobileLoginFields(login: String) -> [String: String] {
        var fields = loginFields(login: login)
        fields["is_app"] = "true"
        return fields
    }

    static func historyFields(memberID: String, start: Int, count: Int) -> [String: String] {
        ["center_id": center, "type": "member_results", "member_id": memberID, "start": String(start), "count": String(count)]
    }

    static func standingsFields(sessionID: String) -> [String: String] {
        ["center_id": center, "type": "session_results", "session_id": sessionID]
    }

    static func rosterFields(sessionID: String) -> [String: String] {
        ["type": "results_by_session", "session_id": sessionID]
    }

    // Only use references published in this race's roster. Prefer the race-specific result.
    static func lapRequests(sessionID: String, driver: PrimoPersonalLapDriver) -> [[String: String]] {
        var requests: [[String: String]] = []
        func fields(result: String = "", member: String = "") -> [String: String] {
            ["type": "results_by_lap", "session_id": sessionID, "result_id": result, "member_id": member]
        }
        if let result = positiveIdentifier(driver.resultID) { requests.append(fields(result: result)) }
        if let member = positiveIdentifier(driver.memberID) { requests.append(fields(member: member)) }
        return requests
    }

    static func parsePersonalLapDrivers(_ html: String) -> [PrimoPersonalLapDriver] {
        let pattern = #"(?is)<div\b([^>]*class=["'][^"']*\brow\b[^"']*["'][^>]*)>"#
        let rows = ArchiveHTML.matches(pattern, in: html)
        let page = html as NSString
        return rows.enumerated().compactMap { index, row in
            guard let tag = ArchiveHTML.group(1, of: row, in: html) else { return nil }
            let start = NSMaxRange(row.range)
            let end = index + 1 < rows.count ? rows[index + 1].range.location : page.length
            let body = page.substring(with: NSRange(location: start, length: end - start))
            guard let name = mobileRowValue("name", in: body) else { return nil }
            return .init(id: index, name: name, rank: mobileRowValue("rank", in: body), bestLap: mobileRowValue("time", in: body),
                         memberID: positiveIdentifier(htmlAttribute("data-member", in: tag)),
                         resultID: positiveIdentifier(htmlAttribute("data-result", in: tag)))
        }
    }

    static func parsePersonalLaps(_ text: String) throws -> [LapResult] {
        if text.isEmpty || text == "error" { return [] }
        let rows = try JSONDecoder().decode([PersonalLapPayload].self, from: Data(text.utf8))
        var laps: [Int: LapResult] = [:]
        for row in rows {
            guard let number = row.lap, number > 0 else { continue }
            let time = positive(row.time_millisecond)
            let sectors = [row.sector_1_millisecond, row.sector_2_millisecond, row.sector_3_millisecond,
                           row.sector_4_millisecond, row.sector_5_millisecond].map(positive)
            guard time != nil || sectors.contains(where: { $0 != nil }) else { continue }
            if laps[number]?.time != nil && time == nil { continue }
            laps[number] = LapResult(id: number, number: number, time: time, sectors: sectors)
        }
        return laps.values.sorted { $0.id < $1.id }
    }

    private static func mobileRowValue(_ name: String, in row: String) -> String? {
        let pattern = #"(?is)<div\b[^>]*class=["'][^"']*\b\#(name)\b[^"']*["'][^>]*>(.*?)</div>"#
        return ArchiveHTML.firstCapture(pattern, in: row).map(ArchiveHTML.plainText).flatMap(PrimoHTML.value)
    }

    private static func positiveIdentifier(_ value: String?) -> String? {
        guard let value, value.wholeMatch(of: /[1-9][0-9]{0,19}/) != nil else { return nil }
        return value
    }

    private static func positive(_ value: Int?) -> Int? {
        guard let value, value > 0 else { return nil }
        return value
    }

    private struct PersonalLapPayload: Decodable {
        let lap: Int?
        let time_millisecond: Int?
        let sector_1_millisecond: Int?
        let sector_2_millisecond: Int?
        let sector_3_millisecond: Int?
        let sector_4_millisecond: Int?
        let sector_5_millisecond: Int?
    }
}

public extension PrimoCabinet {
    static func progressDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        if let date = try? Date(text, strategy: .iso8601) { return date }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // The mobile site also publishes dates like "Dec. 7, 2026 20:15".
        if value.first?.isLetter == true {
            let formatter = DateFormatter()
            formatter.timeZone = ArchiveTime.moscow
            let normalized = value.replacingOccurrences(of: ".", with: "")
            for locale in ["en_US_POSIX", "ru_RU"] {
                formatter.locale = Locale(identifier: locale)
                formatter.dateFormat = "MMM d, yyyy" + (value.contains(":") ? " HH:mm" : "")
                if let date = formatter.date(from: normalized) { return date }
            }
            return nil
        }
        let numeric = value.replacingOccurrences(of: "T", with: " ")
        let parts = numeric.split(separator: " ")
        guard let day = parts.first else { return nil }
        let format = day.prefix(4).allSatisfy(\.isNumber) ? "yyyy-MM-dd" : "dd.MM.yyyy"
        let time = parts.count < 2 ? "" : (parts[1].count > 5 ? " HH:mm:ss" : " HH:mm")
        return ArchiveTime.date(numeric.replacingOccurrences(of: "/", with: "."), format: format + time)
    }

    static func parseMobileProgress(_ html: String) throws -> [PrimoProgressSeries] {
        let pattern = #"(?s)\bgraphic_data\s*=\s*(\{.*?\}|\[.*?\])\s*(?:;|</script\s*>)"#
        guard let raw = ArchiveHTML.firstCapture(pattern, in: html) else {
            if html.range(of: #"class=["'][^"']*\bno_results\b"#, options: .regularExpression) != nil { return [] }
            throw PrimoCabinetError.format
        }
        let payload = try JSONSerialization.jsonObject(with: Data(raw.utf8))
        guard payload is [String: Any] || payload is [Any] else { throw PrimoCabinetError.format }
        let tracks = mobileProgressLabels("track", in: html)
        let karts = mobileProgressLabels("kart", in: html)
        return orderedEntries(payload).flatMap { trackID, track in
            orderedEntries(track).compactMap { kartID, kart in
                var seen = Set<String>()
                let points = orderedEntries(kart).compactMap { key, item -> PrimoProgressSeries.Point? in
                    guard let row = item as? [String: Any], let time = integer(row["time_millisecond"]), time > 0 else { return nil }
                    let id = string(row["session_id"]) ?? key
                    guard seen.insert(id).inserted else { return nil }
                    let date = string(row["date"])
                    return .init(id: id, startedAt: progressDate(date), date: date, race: string(row["race_name"]),
                                 rank: string(row["rank"]), milliseconds: time)
                }
                guard !points.isEmpty else { return nil }
                return PrimoProgressSeries(trackID: trackID, trackName: tracks[trackID], kartID: kartID, kartName: karts[kartID], points: points)
            }
        }
    }

    private static func orderedEntries(_ value: Any) -> [(String, Any)] {
        if let values = value as? [Any] { return values.enumerated().map { (String($0.offset), $0.element) } }
        guard let values = value as? [String: Any] else { return [] }
        return values.sorted { $0.key.compare($1.key, options: .numeric) == .orderedAscending }.map { ($0.key, $0.value) }
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text.isEmpty ? nil : text }
        return (value as? NSNumber)?.stringValue
    }

    private static func integer(_ value: Any?) -> Int? { string(value).flatMap(Int.init) }

    private static func mobileProgressLabels(_ field: String, in html: String) -> [String: String] {
        let pattern = #"(?is)<div\b[^>]*class=["'][^"']*\b\#(field)\b[^"']*["'][^>]*>(.*?)</ul>"#
        guard let list = ArchiveHTML.firstCapture(pattern, in: html) else { return [:] }
        return ArchiveHTML.matches(#"(?is)<li\b([^>]*)>(.*?)</li>"#, in: list).reduce(into: [:]) { labels, match in
            guard let tag = ArchiveHTML.group(1, of: match, in: list), let id = PrimoCabinet.htmlAttribute("data-id", in: tag),
                  let label = ArchiveHTML.group(2, of: match, in: list).map(ArchiveHTML.plainText), !label.isEmpty else { return }
            labels[id] = label
        }
    }
}
