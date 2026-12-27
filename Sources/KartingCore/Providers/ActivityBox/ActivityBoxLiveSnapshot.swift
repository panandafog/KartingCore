import Foundation

public struct ActivityBoxLiveKartSamples: Sendable {
    public struct HeatKey: Codable, Equatable, Sendable {
        public let name: String?
        public let timestamp: Int?

        public init(name: String?, timestamp: Int?) {
            self.name = name
            self.timestamp = timestamp
        }
    }

    public let heat: HeatKey

    public let participantIDs: Set<Int>
    public let lapsByKart: [String: Int]

    public init(heat: HeatKey, participantIDs: Set<Int>, lapsByKart: [String: Int]) {
        self.heat = heat
        self.participantIDs = participantIDs
        self.lapsByKart = lapsByKart
    }
}

public struct ActivityBoxLiveSnapshot: Decodable, Sendable {
    private let state: Int
    private let name: String?
    private let startTimestamp: Int?
    private let clock: Int?
    private let clockStarted: Int?
    private let remainingLaps: Int?
    private let endCondition: Int?
    private let drivers: [Driver]?

    public static func decode(_ data: Data) -> Self? {
        if let snapshot = try? JSONDecoder().decode(Self.self, from: data) { return snapshot }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object.isEmpty else { return nil }
        return Self(state: 0, name: nil, startTimestamp: nil, clock: nil, clockStarted: nil,
                    remainingLaps: nil, endCondition: nil, drivers: nil)
    }

    public func kartSamples(after previous: Self) -> ActivityBoxLiveKartSamples? {
        guard previous.state == 1, state == 1 || state == 4,
              previous.startTimestamp == startTimestamp, previous.name == name else { return nil }
        let earlier = previous.driversByID
        let current = driversByID
        var lapsByKart: [String: Int] = [:]
        for (id, driver) in current {
            guard let before = earlier[id], Self.samePilot(before.personId?.value, driver.personId?.value),
                  let count = driver.laps, count > 0, before.laps == count - 1,
                  let kart = ActivityBoxKartRecord.kartNumber(driver.kart), kart == ActivityBoxKartRecord.kartNumber(before.kart),
                  let time = driver.lastLap, time > 0 else { continue }
            lapsByKart[kart] = min(lapsByKart[kart] ?? time, time)
        }
        guard !lapsByKart.isEmpty else { return nil }
        return ActivityBoxLiveKartSamples(heat: .init(name: name, timestamp: startTimestamp),
                                          participantIDs: Set(earlier.keys).union(current.keys), lapsByKart: lapsByKart)
    }

    private var driversByID: [Int: Driver] {
        let grouped = Dictionary(grouping: drivers ?? []) { $0.id }
        return grouped.reduce(into: [:]) { result, entry in
            if let id = entry.key, id > 0, entry.value.count == 1 { result[id] = entry.value.first }
        }
    }

    public func race(at now: Date, previous: LiveRace? = nil) -> LiveRace {
        let phase: LiveRace.Phase = switch state {
        case 0, 5: .waiting
        case 1: .running
        case 2: .paused
        case 3: .stopped
        case 4: .finished
        default: .snapshot
        }
        guard phase != .waiting else { return LiveRace(name: "", drivers: [], flag: .waiting) }

        let title = name?.replacingOccurrences(of: "[HEAT]", with: "Заезд") ?? ""
        let id = "\(startTimestamp ?? 0):\(title)"
        var seen: Set<String> = []
        var rows = sortLiveDrivers((drivers ?? []).enumerated().map { $0.element.result(index: $0.offset) }.filter {
            seen.insert($0.id).inserted
        })
        var identity = LiveRace(id: id, name: title, drivers: rows, flag: phase)
        identity.identifySession(after: previous, at: now)
        let lastNewLap = previous.map(LiveHeat.init) == LiveHeat(identity)
            ? Self.updateProgress(in: &rows, previous: previous, phase: phase, at: now) : nil
        let startedAt = startTimestamp.flatMap { timestamp -> Date? in
            guard timestamp > 0 else { return nil }
            let date = Date(timeIntervalSince1970: Double(timestamp))
            guard date <= now.addingTimeInterval(5) else { return nil }
            return date
        }
        // The feed can encode the scheduled Moscow slot as UTC. It is not a measured start.
        let slot = startTimestamp.flatMap { raw -> Date? in
            let stamp = Date(timeIntervalSince1970: Double(raw))
            let local = stamp.addingTimeInterval(-Double(ArchiveTime.moscow.secondsFromGMT(for: stamp)))
            guard stamp > now, (-5400...300).contains(local.timeIntervalSince(now)) else { return nil }
            return local
        }
        var result = LiveRace(id: id, name: title, drivers: LiveRace.withIntervals(rows), flag: phase, lastNewLap: lastNewLap,
                              progress: progress, startedAt: startedAt, rankingSlot: slot)
        result.localStart = identity.localStart
        return result
    }

    private var progress: LiveRace.Progress? {
        if endCondition == 2, let remainingLaps, remainingLaps >= 0 { return .remainingLaps(remainingLaps, total: nil) }
        guard clockStarted == 1, let clock, clock >= 0 else { return nil }
        switch endCondition {
        case 0: return .elapsed(seconds: clock / 1000)
        case 1, 3: return .remainingTime(seconds: clock / 1000)
        default: return nil
        }
    }

    private static func samePilot(_ before: String?, _ current: String?) -> Bool {
        // A missing person ID is common. Two different known IDs rule out continuity.
        before == nil || current == nil || before == current
    }

    private static func updateProgress(in rows: inout [LiveDriver], previous: LiveRace?,
                                       phase: LiveRace.Phase, at now: Date) -> Date? {
        guard let previous else { return nil }
        let earlier = Dictionary(previous.drivers.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lastNewLap = previous.lastNewLap
        for index in rows.indices {
            let row = rows[index]
            guard let before = earlier[row.id], samePilot(before.activityBoxPersonID, row.activityBoxPersonID),
                  let laps = row.laps, let previousLaps = before.laps else { continue }
            if laps > previousLaps { lastNewLap = now }
            guard phase == .running, previous.flag == .running, !row.id.hasPrefix("kart:"),
                  row.kart == before.kart else { continue }
            if laps == previousLaps {
                rows[index].lapStartedAt = before.lapStartedAt
            } else if laps > previousLaps, row.lastLap != nil {
                rows[index].lapStartedAt = now
            }
        }
        return lastNewLap
    }

    private enum CodingKeys: String, CodingKey {
        case state = "S", name = "N", startTimestamp = "T", clock = "C", clockStarted = "CS"
        case remainingLaps = "L", endCondition = "E", drivers = "D"
    }

    // M is webMemberId in the Android client. Its relationship to personId is unverified.
    public func identityDiagnostic(owner: String?) -> String? {
        guard let drivers, !drivers.isEmpty else { return nil }
        let members = drivers.compactMap { $0.webMemberID?.value }
        let zero = drivers.filter { $0.webMemberID?.isZero == true }.count
        let absent = drivers.filter { $0.webMemberID == nil }.count
        let same = drivers.filter { $0.personId?.value != nil && $0.personId?.value == $0.webMemberID?.value }
        let ownerMatches = owner.map { id in String(members.filter { $0 == id }.count) } ?? "?"
        return "Activity Box rows=\(drivers.count) M=\(members.count) distinct=\(Set(members).count) "
            + "zero=\(zero) missingOrNull=\(absent) invalid=\(drivers.count - members.count - zero - absent) "
            + "personId=\(drivers.compactMap { $0.personId?.value }.count) M=personId matches=\(same.count) ownerMatches=\(ownerMatches)"
    }

    private struct WebMemberID: Decodable {
        let value: String?
        let isZero: Bool

        init(from decoder: any Decoder) throws {
            value = try ActivityBoxPilotIdentity.PersonID(from: decoder).value
            let field = try decoder.singleValueContainer()
            isZero = (try? field.decode(UInt64.self)) == 0 || (try? field.decode(String.self)) == "0"
        }
    }

    private struct Driver: Decodable {
        let webMemberID: WebMemberID?
        let id: Int?
        let personId: ActivityBoxPilotIdentity.PersonID?
        let name: String?
        let kart: String?
        let position: Int?
        let laps: Int?
        let lastLap: Int?
        let bestLap: Int?
        let averageLap: Int?
        let gap: String?

        func result(index: Int) -> LiveDriver {
            let key = positive(id).map(String.init) ?? "kart:\(kart ?? ""):\(index)"
            return LiveDriver(id: key, position: positive(position), name: name, kart: kart,
                       laps: laps.flatMap { $0 >= 0 ? $0 : nil }, lastLap: positive(lastLap), bestLap: positive(bestLap),
                       leaderGap: leaderGap, averageLap: positive(averageLap), activityBoxPersonID: personId?.value,
                       diagnosticWebMemberID: webMemberID?.value)
        }

        private var leaderGap: LiveGap? {
            guard let gap, gap.hasPrefix("+") else { return nil }
            let value = gap.dropFirst().trimmingCharacters(in: .whitespaces)
            if let milliseconds = ArchiveTime.milliseconds(value.replacingOccurrences(of: ",", with: ".")) {
                return .milliseconds(milliseconds)
            }
            let parts = value.split(whereSeparator: \.isWhitespace)
            guard parts.count == 2, parts[1].lowercased().hasPrefix("круг"), let laps = Int(parts[0]), laps > 0 else { return nil }
            return .laps(laps)
        }

        private func positive(_ value: Int?) -> Int? { value.flatMap { $0 > 0 ? $0 : nil } }

        private enum CodingKeys: String, CodingKey {
            case id = "D", name = "N", kart = "K", position = "P", laps = "L"
            case lastLap = "T", bestLap = "B", averageLap = "A", gap = "G", personId, webMemberID = "M"
        }
    }
}
