import Foundation

public extension TimingProfileReference {
    init?(_ path: String?, kind: Kind, relativeTo page: URL) {
        guard let track = TimingProfileParser.track(on: page),
              let id = TimingProfileParser.linkedID(path, section: kind.rawValue, relativeTo: page) else { return nil }
        self.init(track: track, kind: kind, id: id)
    }

    var url: URL {
        TimingArchiveParser.baseURL.appending(path: track.rawValue).appending(path: kind.rawValue).appending(path: String(id))
    }
}

public enum TimingProfileParser {
    public static func parseRecentPilots(_ html: String, url: URL) -> [Pilot] {
        let pattern = #"(?is)<a\b[^>]*\bhref=["']([^"']*/drivers/\d+(?:\?[^"']*)?)["'][^>]*>(.*?)</a>"#
        var seen: Set<TimingProfileReference> = []
        return ArchiveHTML.matches(pattern, in: html).compactMap { match in
            let path = ArchiveHTML.group(1, of: match, in: html)
            guard let reference = TimingProfileReference(path, kind: .driver, relativeTo: url),
                  let label = ArchiveHTML.group(2, of: match, in: html).map(ArchiveHTML.plainText), !label.isEmpty,
                  seen.insert(reference).inserted else { return nil }
            return Pilot(reference: reference, name: label)
        }
    }

    public static func parsePilotRankings(_ html: String, url: URL) throws -> [PilotRanking] {
        var rankings: [PilotRanking] = []
        var seen: Set<TimingProfileReference> = []
        let rows = try rankingRows(in: html)
        for cells in rows {
            guard cells.count == 6,
                  let reference = TimingProfileReference(href(in: cells[1]), kind: .driver, relativeTo: url),
                  let bestLap = ArchiveTime.milliseconds(ArchiveHTML.plainText(cells[3])),
                  seen.insert(reference).inserted else { continue }
            let name = ArchiveHTML.plainText(cells[1])
            rankings.append(PilotRanking(pilot: Pilot(reference: reference, name: name.isEmpty ? nil : name), bestLap: bestLap))
        }
        if rankings.isEmpty && !rows.isEmpty { throw ArchiveError.format }
        return rankings
    }

    public static func parseKartRankings(_ html: String, url: URL) throws -> [KartRanking] {
        let rows = try rankingRows(in: html)
        var seen: Set<TimingProfileReference> = []
        let rankings = rows.compactMap { cells -> KartRanking? in
            guard cells.count == 5,
                  let reference = TimingProfileReference(href(in: cells[0]), kind: .kart, relativeTo: url),
                  let bestLap = ArchiveTime.milliseconds(ArchiveHTML.plainText(cells[1])),
                  seen.insert(reference).inserted else { return nil }
            return KartRanking(id: reference, bestLap: bestLap)
        }
        if rankings.isEmpty && !rows.isEmpty { throw ArchiveError.format }
        return rankings
    }

    public static func rankingURL(for scope: TimingRankingScope, kind: TimingProfileReference.Kind) -> URL {
        let url = TimingArchiveParser.baseURL.appending(path: scope.track.rawValue).appending(path: kind.rawValue)
        return timesURL(url, period: scope.period)
    }

    private static func rankingRows(in html: String) throws -> [[String]] {
        if let body = ArchiveHTML.firstCapture(#"(?is)<tbody\b[^>]*>(.*?)</tbody>"#, in: html) {
            return captures(#"(?is)<tr\b[^>]*>(.*?)</tr>"#, in: body).map { captures(#"(?is)<td\b[^>]*>(.*?)</td>"#, in: $0) }
        }
        if html.range(of: #">\s*No (?:data|results)\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return []
        }
        throw ArchiveError.format
    }

    public static func url(for reference: TimingProfileReference, period: TimingPeriod) -> URL {
        reference.kind == .kart ? timesURL(reference.url, period: period) : reference.url
    }

    private static func timesURL(_ baseURL: URL, period: TimingPeriod) -> URL {
        var url = baseURL
        url.append(queryItems: [URLQueryItem(name: "m", value: "times"), URLQueryItem(name: "p", value: period.rawValue)])
        return url
    }

    public static func parse(_ html: String, reference: TimingProfileReference, now: Date = .now) throws -> TimingProfile {
        let isDriver = reference.kind == .driver
        let heading = isDriver ? "h2" : "h4"
        let pattern = #"(?is)<\#(heading)\b[^>]*>(.*?)</\#(heading)>"#
        guard let title = ArchiveHTML.firstCapture(pattern, in: html).map(ArchiveHTML.plainText), !title.isEmpty,
              isDriver || title == "Kart \(reference.id)" else { throw ArchiveError.format }

        let counterpartKind: TimingProfileReference.Kind = isDriver ? .kart : .driver
        let lapCount = isDriver ? count("Laps", in: html) : nil
        let heatCount = isDriver ? count("Heats", in: html) : nil
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ArchiveTime.moscow
        let year = calendar.component(.year, from: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now

        let body = ArchiveHTML.firstCapture(#"(?is)<tbody\b[^>]*>(.*?)</tbody>"#, in: html) ?? ""
        let rows = captures(#"(?is)<tr\b[^>]*>(.*?)</tr>"#, in: body)
        let results = rows.enumerated().compactMap { index, row -> TimingProfileResult? in
            let cells = captures(#"(?is)<td\b[^>]*>(.*?)</td>"#, in: row)
            guard cells.count == 4 else { return nil }
            let heatCell = cells[isDriver ? 0 : 2]
            guard let heatID = linkedID(href(in: heatCell), section: "heats", relativeTo: reference.url),
                  let time = ArchiveTime.milliseconds(ArchiveHTML.plainText(cells[isDriver ? 2 : 0])) else { return nil }
            let counterpartCell = cells[1]
            let counterpart = TimingProfileReference(href(in: counterpartCell), kind: counterpartKind, relativeTo: reference.url)
            let when = ArchiveHTML.plainText(cells[3])
            var date = ArchiveTime.date("\(year) \(when)", format: "yyyy MMM d, HH:mm")
            if let candidate = date, candidate >= tomorrow {
                date = ArchiveTime.date("\(year - 1) \(when)", format: "yyyy MMM d, HH:mm")
            }
            let counterpartName = ArchiveHTML.plainText(counterpartCell)
            let heat = HeatSummary(id: heatID, name: unbrandedRaceText(ArchiveHTML.plainText(heatCell)) ?? archiveText("Заезд"),
                                   date: date?.formatted(ArchiveTime.archiveDate) ?? when,
                                   time: date?.formatted(ArchiveTime.archiveClock) ?? "",
                                   driverCount: nil)
            return TimingProfileResult(id: index, heat: heat, lapTime: time, date: date, when: when,
                                       counterpart: counterpart, counterpartName: counterpartName.isEmpty ? nil : counterpartName)
        }
        if results.isEmpty && !rows.isEmpty && (!isDriver || (heatCount ?? 0) > 0) { throw ArchiveError.format }
        return TimingProfile(name: isDriver ? title : "Карт №\(reference.id)", lapCount: lapCount,
                             heatCount: heatCount, results: results, activityDays: isDriver ? activityDays(in: html) : [])
    }

    private struct ActivityCalendar: Decodable { let values: [String: Int] }

    private static func activityDays(in html: String) -> [Date] {
        let pattern = #"(?is)<script\b[^>]*\bid=["']calendar-heatmap-data["'][^>]*>(.*?)</script>"#
        guard let json = ArchiveHTML.firstCapture(pattern, in: html),
              let calendar = try? JSONDecoder().decode(ActivityCalendar.self, from: Data(json.utf8)) else { return [] }
        return calendar.values.compactMap { day, laps in
            laps > 0 ? ArchiveTime.date(day, format: "yyyy-MM-dd") : nil
        }.sorted(by: >)
    }

    public static func track(on url: URL) -> RaceTrack? {
        let components = url.pathComponents
        guard url.scheme == "https", url.host == TimingArchiveParser.baseURL.host,
              components.count >= 3, components[1] == "tracks",
              let track = RaceTrack(rawValue: components[2]) else { return nil }
        return track
    }

    public static func linkedID(_ path: String?, section: String, relativeTo page: URL) -> Int? {
        guard let path, let url = URL(string: path, relativeTo: page)?.absoluteURL,
              let track = track(on: page), self.track(on: url) == track else { return nil }
        let components = url.pathComponents
        guard components.count == 5, components[3] == section, let id = Int(components[4]), id > 0 else { return nil }
        return id
    }

    private static func captures(_ pattern: String, in text: String) -> [String] {
        ArchiveHTML.matches(pattern, in: text).compactMap { ArchiveHTML.group(1, of: $0, in: text) }
    }

    private static func href(in cell: String) -> String? {
        ArchiveHTML.firstCapture(#"(?is)<a\b[^>]*\bhref=["']([^"']+)["']"#, in: cell)
    }

    private static func count(_ label: String, in html: String) -> Int? {
        let pattern = #"(?is)<b\b[^>]*>\s*\#(label):\s*</b>\s*(\d+)"#
        return ArchiveHTML.firstCapture(pattern, in: html).flatMap(Int.init)
    }
}
