import Foundation

public enum PrimoArchiveParser {
    public static let url = URL(string: "https://kart-center.com/en/results/primo-karting")!

    public static func replayURL(_ id: Int) -> URL {
        URL(string: "https://kart-center.com/api/replay/")!.appending(path: String(id))
    }

    public struct Session: Sendable {
        public let heat: HeatSummary
        public let start: Date
        public let drivers: [DriverResult]
    }

    public static func history(_ html: String, before cursor: Int?) throws -> ArchivePage {
        try history(sessions: sessions(html, before: cursor), before: cursor)
    }

    public static func history(sessions: [Session], before cursor: Int?) -> ArchivePage {
        let grouped = Dictionary(grouping: sessions, by: \.heat.date)
        var seen = Set<String>()
        let days = sessions.compactMap { session -> RaceDay? in
            let date = session.heat.date
            guard seen.insert(date).inserted else { return nil }
            return RaceDay(id: date, heats: grouped[date, default: []].map(\.heat))
        }
        return ArchivePage(days: days, nextCursor: sessions.last.map { Int($0.start.timeIntervalSince1970) }, before: cursor)
    }

    public static func historyURL(before cursor: Int?, from start: Date? = nil) -> URL {
        var url = Self.url
        if let start { url.append(queryItems: [.init(name: "from", value: Self.queryDate(start))]) }
        let upper = cursor.map { Date(timeIntervalSince1970: Double($0)) }
        if let upper { url.append(queryItems: [.init(name: "to", value: Self.queryDate(upper))]) }
        return url
    }

    public static func sessions(_ html: String, before cursor: Int?, from start: Date? = nil) throws -> [Session] {
        let upper = cursor.map { Date(timeIntervalSince1970: Double($0)) }
        let sessions = try parseSessions(html)
        return sessions.filter { session in
            (upper.map { session.start < $0 } ?? true) && (start.map { session.start >= $0 } ?? true)
        }
    }

    public static func results(_ html: String, id: Int, replay data: Data?) throws -> HeatDetails {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let replay = data.flatMap { try? decoder.decode(Replay.self, from: $0) }
        var details = try parseDetails(html, url: url.appending(path: String(id)))
        let groups = Dictionary(grouping: details.drivers, by: DriverKey.init)
        let laps = replay?.lapsByDriver(for: details.drivers) ?? [:]
        for index in details.drivers.indices {
            let driver = details.drivers[index]
            let key = DriverKey(driver)
            guard groups[key]?.count == 1 else { continue }
            let recorded = laps[key] ?? []
            details.drivers[index].lapResults = recorded
            details.drivers[index].bestLapNumber = recorded.first { $0.time == ArchiveTime.milliseconds(driver.bestLap) }?.number
        }
        details.lapDataUnavailable = details.drivers.allSatisfy { $0.lapResults.isEmpty }
        return details
    }

    public static func kartRankings(_ sessions: [Session]) -> [KartRanking] {
        var samples: [TimingProfileReference: [TimingProfileResult]] = [:]
        for session in sessions {
            for driver in session.drivers {
                guard let kart = driver.kartProfile, let lap = ArchiveTime.milliseconds(driver.bestLap) else { continue }
                samples[kart, default: []].append(TimingProfileResult(
                    id: session.heat.id, heat: session.heat, lapTime: lap, date: session.start, when: "",
                    counterpart: nil, counterpartName: driver.publishedName
                ))
            }
        }
        return samples.compactMap { kart, results in
            guard let best = results.map(\.lapTime).min() else { return nil }
            return KartRanking(id: kart, bestLap: best, sample: KartLapSample(results: results))
        }
    }

    public static func parseSessions(_ html: String) throws -> [Session] {
        let pattern = #"(?is)<h3>\s*<a\b[^>]*href="/en/results/primo-karting/(\d+)"[^>]*>(.*?)</a>(.*?)</p>\s*<div\b[^>]*>\s*(<table\b.*?</table>)"#
        let sessions = ArchiveHTML.matches(pattern, in: html).compactMap { match -> Session? in
            guard let id = ArchiveHTML.group(1, of: match, in: html).flatMap(Int.init),
                  let title = ArchiveHTML.group(2, of: match, in: html),
                  let header = ArchiveHTML.group(3, of: match, in: html), let date = start(in: header),
                  let table = ArchiveHTML.group(4, of: match, in: html) else { return nil }
            let rows = drivers(in: table)
            let heat = HeatSummary(id: id, name: ArchiveHTML.plainText(title), date: date.formatted(ArchiveTime.archiveDate),
                                   time: date.formatted(ArchiveTime.archiveClock), driverCount: rows.count,
                                   configuration: configuration(in: header), source: .kartCenterArchive)
            return Session(heat: heat, start: date, drivers: rows)
        }
        if sessions.isEmpty && !html.contains("No archived results") && !html.contains("No sessions match") {
            throw ArchiveError.format
        }
        return sessions.sorted { $0.start > $1.start }
    }

    static func parseDetails(_ html: String, url: URL) throws -> HeatDetails {
        guard let header = ArchiveHTML.firstCapture(#"(?is)(<h1\b.*?<p class="session-sub">.*?</p>)"#, in: html),
              let startedAt = start(in: header),
              let table = ArchiveHTML.firstCapture(#"(?is)Final classification</h2>\s*<div\b[^>]*>\s*(<table\b.*?</table>)"#, in: html) else {
            throw ArchiveError.format
        }
        let title = ArchiveHTML.firstCapture(#"(?is)<h1\b[^>]*>([^<]+)"#, in: header).map(ArchiveHTML.plainText)
        let metadata = configuration(in: header).map { [ResultFact(label: "Конфигурация", value: $0)] } ?? []
        return HeatDetails(sourceURL: url, title: title, startedAt: startedAt, metadata: metadata, drivers: drivers(in: table))
    }

    public static func start(in html: String) -> Date? {
        ArchiveHTML.firstCapture(#"(?i)<time\b[^>]*datetime="([^"]+)""#, in: html).flatMap {
            try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse($0)
        }
    }

    private static func configuration(in html: String) -> String? {
        ArchiveHTML.firstCapture(#"(?is)<p class="session-sub">(.*?)\s*—\s*<time"#, in: html).map(ArchiveHTML.plainText)
    }

    private static func queryDate(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
    }

    private static func drivers(in table: String) -> [DriverResult] {
        let columns = PrimoHTML.cells("th", in: table)
        return ArchiveHTML.matches(#"(?is)<tr\b[^>]*>(.*?)</tr>"#, in: table).enumerated().compactMap { index, match in
            guard let row = ArchiveHTML.group(1, of: match, in: table) else { return nil }
            let cells = PrimoHTML.cells("td", in: row)
            guard cells.count == columns.count else { return nil }
            func value(_ column: String) -> String? {
                guard let index = columns.firstIndex(of: column) else { return nil }
                return PrimoHTML.value(cells[index])
            }
            let name = value("Driver")
            let kart = value("Kart")
            let kartProfile = kart.flatMap(Int.init).flatMap { TimingProfileReference(track: .primo, kind: .kart, id: $0) }
            guard name != nil || kartProfile != nil else { return nil }
            let facts = ["S1", "S2", "S3", "S4", "S5", "Last lap", "Interval"].compactMap { column -> ResultFact? in
                guard let text = value(column) else { return nil }
                let label = ["Last lap": "Последний круг", "Interval": "Интервал"][column] ?? column
                return ResultFact(label: label, value: text)
            }
            return DriverResult(id: index, position: value("Pos."), name: name ?? "", kart: kart, laps: value("Laps").flatMap(Int.init),
                                bestLap: value("Best lap"), leaderGap: value("Gap"), kartProfile: kartProfile, facts: facts)
        }
    }
}

private extension PrimoArchiveParser {
    struct Replay: Decodable {
        struct Frame: Decodable {
            let rows: [Row]
        }

        struct Row: Decodable {
            let position: Int?
            let kartNo: String?
            let driver: String?
            let s1: String?
            let s2: String?
            let s3: String?
            let s4: String?
            let s5: String?
            let lastLap: String?
            let laps: Int?
            let gap: String?
            let interval: String?

            var name: String? {
                driver.flatMap { PrimoHTML.value($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
        }

        let frames: [Frame]

        func lapsByDriver(for drivers: [DriverResult]) -> [DriverKey: [LapResult]] {
            // Kart numbers are evidence only within this heat, and only if both sources
            // have one anonymous occupant. A later conflict invalidates the entire trace.
            let grid = Dictionary(grouping: drivers, by: { $0.kartProfile?.id })
            var eligible = Set(grid.compactMap { kart, rows in
                rows.count == 1 && rows[0].publishedName == nil ? kart : nil
            })
            var lastNumber: [Int: Int] = [:]
            var laps: [DriverKey: [Int: LapResult]] = [:]
            for frame in frames {
                var seen = Set<Int>()
                for row in frame.rows {
                    let key: DriverKey
                    let time = ArchiveTime.milliseconds(row.lastLap)
                    if let kart = row.kartNo.flatMap(Int.init), eligible.contains(kart) {
                        key = .kart(kart)
                        guard row.name == nil, seen.insert(kart).inserted else {
                            eligible.remove(kart)
                            laps[key] = nil
                            continue
                        }
                        if let number = row.laps {
                            let previous = laps[key]?[number]?.time
                            guard number >= lastNumber[kart, default: 0], previous == nil || time == nil || previous == time else {
                                eligible.remove(kart)
                                laps[key] = nil
                                continue
                            }
                            lastNumber[kart] = number
                        }
                    } else if let name = row.name {
                        key = .pilot(name, row.kartNo)
                    } else {
                        continue
                    }
                    guard let number = row.laps, number > 0, let time else { continue }
                    guard laps[key]?[number] == nil else { continue }
                    var sectors = [row.s1, row.s2, row.s3]
                    if row.s4 != nil || row.s5 != nil { sectors.append(row.s4) }
                    if let s5 = row.s5 { sectors.append(s5) }
                    laps[key, default: [:]][number] = LapResult(
                        id: number, number: number, time: time, position: row.position.map(String.init), gap: row.gap,
                        interval: row.interval, sectors: sectors.map(ArchiveTime.milliseconds)
                    )
                }
            }
            return laps.mapValues { $0.values.sorted { $0.id < $1.id } }
        }
    }

    enum DriverKey: Hashable {
        case pilot(String, String?)
        case kart(Int)

        init(_ result: DriverResult) {
            if result.publishedName == nil, let kart = result.kartProfile?.id {
                self = .kart(kart)
            } else {
                self = .pilot(result.name, result.kart)
            }
        }
    }
}

public enum PrimoHTML {
    public static func cells(_ tag: String, in html: String) -> [String] {
        ArchiveHTML.matches("(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)>", in: html).compactMap {
            ArchiveHTML.group(1, of: $0, in: html).map(ArchiveHTML.plainText)
        }
    }

    public static func value(_ text: String) -> String? {
        ["", "-", "–", "—"].contains(text) ? nil : text
    }
}
