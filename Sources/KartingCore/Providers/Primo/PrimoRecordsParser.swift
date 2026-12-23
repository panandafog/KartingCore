import Foundation

public struct PublicRecordGroup: Identifiable, Sendable {
    public struct Record: Identifiable, Sendable, Encodable {
        public let rank: Int
        public let name: String
        public let lapTime: Int
        public var id: Int { rank }
    }

    public let id: String
    public let title: String
    public let subtitle: String?
    public let source: DataSource
    public let records: [Record]
}

public enum PrimoRecordsParser {
    public static let widget = URL(string: "https://www.apex-timing.com/gokarts/mini_leaderboards.php?center=51")!

    public static func parseWidget(_ page: String) -> [PublicRecordGroup] {
        ArchiveHTML.matches(#"(?is)<section\b[^>]*class="slide"[^>]*>(.*?)</section>"#, in: page).enumerated().compactMap { index, match in
            guard let section = ArchiveHTML.group(1, of: match, in: page),
                  let title = ArchiveHTML.firstCapture(#"(?is)<h2\b[^>]*>(.*?)</h2>"#, in: section) else { return nil }
            let records = ArchiveHTML.matches(#"(?is)<li\b[^>]*class="result\b[^>]*>(.*?)</li>"#, in: section)
                .compactMap { row -> PublicRecordGroup.Record? in
                    guard let html = ArchiveHTML.group(1, of: row, in: section),
                          let name = Self.text(className: "result_name", in: html),
                          let rank = Self.text(className: "result_rank", in: html).flatMap(Int.init),
                          let time = ArchiveTime.milliseconds(Self.text(className: "result_value", in: html)) else { return nil }
                    return .init(rank: rank, name: name, lapTime: time)
                }
            guard !records.isEmpty else { return nil }
            return PublicRecordGroup(id: "apex-\(index)", title: ArchiveHTML.plainText(title),
                                     subtitle: Self.text(className: "kart_chip", in: section), source: .apexRecords, records: records)
        }
    }

    public static func parseHallOfFame(_ page: String) -> PublicRecordGroup? {
        guard let section = ArchiveHTML.firstCapture(#"(?is)<section class="records-sec"[^>]*>(.*?)</section>"#, in: page) else { return nil }
        let records = ArchiveHTML.matches(#"(?is)<tr\b[^>]*>(.*?)</tr>"#, in: section).compactMap { match -> PublicRecordGroup.Record? in
            guard let row = ArchiveHTML.group(1, of: match, in: section) else { return nil }
            let cells = PrimoHTML.cells("td", in: row)
            guard cells.count == 3, let rank = Int(cells[0]), let time = ArchiveTime.milliseconds(cells[1]) else { return nil }
            return .init(rank: rank, name: cells[2], lapTime: time)
        }
        guard !records.isEmpty else { return nil }
        return PublicRecordGroup(id: "kart-center", title: archiveText("Рекорды из архива"), subtitle: nil,
                                 source: .kartCenterArchive, records: records)
    }

    private static func text(className: String, in html: String) -> String? {
        ArchiveHTML.firstCapture("(?is)<[^>]+class=\"\(className)\"[^>]*>([^<]*)<", in: html).map(ArchiveHTML.plainText)
    }
}
