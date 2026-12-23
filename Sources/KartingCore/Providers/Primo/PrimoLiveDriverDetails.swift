import Foundation

/// Apex addresses a row on the current board. The race ID stays local so
/// callers can drop a response when the board changes during a request.
public struct PrimoLiveDetailsRequest: Encodable, Sendable {
    public let url = URL(string: "https://live-data.apex-timing.com/live-timing/commonv2/functions/request.php")!
    public let origin = ApexLiveState.origin
    public let port = "8300"
    public let laps: String
    public let info: String

    public init(reference: PrimoLiveDriverReference, lapLimit: Int) throws {
        guard !reference.raceID.isEmpty, lapLimit > 0 else { throw ArchiveError.format }
        let driver = "D\(reference.driverID)"
        laps = "D#-\(lapLimit)#\(driver).L"
        info = "D#-999#\(driver).P#1#\(driver).INF"
    }

    public static func response(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "error" { return "" }
        guard !trimmed.hasPrefix("<") else { throw ArchiveError.format }
        return trimmed
    }
}

public struct PrimoLiveDriverDetails: Sendable {
    public struct PitStop: Identifiable, Encodable, Sendable {
        public let id: Int
        public let lap: Int?
        public let duration: Int
    }

    public let laps: [LapResult]
    public let pits: [PitStop]
    public let memberID: String?
    public let infoAvailable: Bool

    public static func parse(laps lapResponse: String, info: String?, reference: PrimoLiveDriverReference) -> PrimoLiveDriverDetails {
        let driverID = reference.driverID
        let prefix = "D\(driverID)."
        var laps: [Int: LapResult] = [:]
        for line in lapResponse.split(whereSeparator: \.isNewline) where line.hasPrefix(prefix + "L") {
            let parts = line.dropFirst(prefix.count + 1).split(separator: "#", maxSplits: 1)
            guard parts.count == 2, let number = positive(parts[0]) else { continue }
            let times = parts[1].split(separator: "|", omittingEmptySubsequences: false).prefix(4).map(milliseconds)
            guard times.count == 4, let time = times[3] else { continue }
            laps[number] = LapResult(id: number, number: number, time: time, sectors: Array(times.prefix(3)))
        }

        var pits: [Int: PrimoLiveDriverDetails.PitStop] = [:]
        var members = Set<String>()
        for line in (info ?? "").split(whereSeparator: \.isNewline) where line.hasPrefix(prefix) {
            let fields = line.dropFirst(prefix.count).split(separator: "#", maxSplits: 1)
            guard fields.count == 2 else { continue }
            if fields[0] == "INF" {
                if let id = member(in: fields[1], driverID: driverID) { members.insert(id) }
            } else if fields[0].hasPrefix("P"), Int(fields[0].dropFirst()) != nil {
                let values = fields[1].split(separator: "|", omittingEmptySubsequences: false)
                guard values.count >= 5, let id = positive(values[0]), let duration = milliseconds(values[4]) else { continue }
                pits[id] = .init(id: id, lap: positive(values[1]), duration: duration)
            }
        }
        return .init(laps: laps.values.sorted { $0.id < $1.id }, pits: pits.values.sorted { $0.id < $1.id },
                     memberID: members.count == 1 ? members.first : nil, infoAvailable: info != nil)
    }

    private static func milliseconds(_ value: Substring) -> Int? {
        guard let digits = value.prefixMatch(of: /[0-9]+/)?.output else { return nil }
        return positive(digits)
    }

    private static func positive(_ value: Substring) -> Int? {
        guard let number = Int(value), number > 0 else { return nil }
        return number
    }

    private static func member(in info: Substring, driverID: String) -> String? {
        guard let opening = ArchiveHTML.firstCapture(#"^\s*<([a-zA-Z][^<>]*)>"#, in: String(info)),
              let id = attribute("id", in: opening), id == driverID || id == "r" + driverID,
              attribute("center", in: opening) == PrimoCabinet.center,
              let member = attribute("member", in: opening),
              member.wholeMatch(of: /[1-9][0-9]{0,17}/) != nil else { return nil }
        return member
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        ArchiveHTML.firstCapture(#"(?i)\s\#(name)\s*=\s*["']([^"']*)["']"#, in: tag)
    }
}
