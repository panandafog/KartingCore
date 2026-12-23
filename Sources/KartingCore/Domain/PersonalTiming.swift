import Foundation

public enum LiveTimingOrigin: Sendable {
    case standard, activityBox
}

public struct PrimoLiveDriverReference: Hashable, Sendable {
    public let raceID: String
    public let driverID: String

    public init?(raceID: String?, driverID: String) {
        let digits = driverID.hasPrefix("r") ? String(driverID.dropFirst()) : driverID
        guard let raceID, digits.wholeMatch(of: /[0-9]{1,12}/) != nil else { return nil }
        self.raceID = raceID
        self.driverID = digits
    }
}

/// A nickname only identifies which row to ask Apex about. Never use a timing
/// row ID as an account ID or carry it over to another heat.
public struct PrimoLiveCandidate: Equatable, Sendable {
    public let member: String
    public let rowID: String
    public let reference: PrimoLiveDriverReference

    public init?(race: LiveRace, nickname: String?, member: String) {
        guard let raceID = race.id, !raceID.isEmpty,
              let name = nickname?.trimmingCharacters(in: .whitespacesAndNewlines),
              !["", "-", "–", "—"].contains(name), member.wholeMatch(of: /[1-9][0-9]{0,17}/) != nil else { return nil }
        let rows = race.drivers.filter {
            $0.name?.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame
        }
        guard rows.count == 1, let row = rows.first,
              let reference = PrimoLiveDriverReference(raceID: raceID, driverID: row.id),
              race.drivers.filter({ PrimoLiveDriverReference(raceID: raceID, driverID: $0.id) == reference }).count == 1 else {
            return nil
        }
        self.member = member
        self.rowID = row.id
        self.reference = reference
    }

    public func verified(by publishedMember: String?) -> PrimoLiveDriverReference? {
        member == publishedMember ? reference : nil
    }
}

public struct DriverDisplayTarget: Sendable {
    private let heat: LiveHeat
    public let raceID: String?
    public let raceName: String
    public let origin: LiveTimingOrigin?
    public let driverID: String
    public let kart: String?

    public init(driver: LiveDriver, race: LiveRace, origin: LiveTimingOrigin?) {
        heat = LiveHeat(race)
        raceID = race.id
        raceName = race.name
        self.origin = origin
        driverID = driver.id
        kart = driver.kart
    }

    public func resolve(_ race: LiveRace?, origin: LiveTimingOrigin?) -> LiveDriver? {
        guard self.origin == origin, let race, LiveHeat(race) == heat else { return nil }
        if driverID.hasPrefix("kart:") {
            guard let kart, !kart.isEmpty else { return nil }
            let matches = race.drivers.filter { $0.kart == kart }
            return matches.count == 1 ? matches.first : nil
        }
        let matches = race.drivers.filter { $0.id == driverID }
        return matches.count == 1 ? matches.first : nil
    }
}

public struct DriverDisplayLaps: Sendable {
    public init() {}

    public private(set) var laps: Int?
    public private(set) var last: Int?
    public private(set) var previous: Int?
    public private(set) var passing: Date?
    public private(set) var record = false
    private var best: Int?

    public var delta: Int? {
        guard let last, let previous else { return nil }
        return last - previous
    }

    public mutating func update(_ driver: LiveDriver?, at now: Date) {
        guard let driver else { self = Self(); return }
        let time = driver.lastLap.flatMap { $0 > 0 ? $0 : nil }
        let supplied = driver.previousLap.flatMap { $0 > 0 ? $0 : nil }
        if let count = driver.laps, let laps, count > laps, count - laps == 1 {
            previous = supplied ?? last
            passing = time == nil ? nil : now
            record = time.map { current in best.map { current < $0 } ?? false } ?? false
        } else if driver.laps != laps || time != last {
            previous = supplied
            passing = nil
            record = false
        } else if let supplied {
            previous = supplied
        }
        last = time
        laps = driver.laps
        best = driver.bestLap
    }
}

public enum PersonalTiming {
    // Row IDs belong to the feed, not necessarily to the pilot.
    public struct Identity: Sendable {
        public var person: String?
        public var archive: TimingProfileReference?
        public var verifiedPrimo: PrimoLiveDriverReference?
        public var portraits: ActivityBoxRacePortraits?

        public init(person: String? = nil, archive: TimingProfileReference? = nil,
                    verifiedPrimo: PrimoLiveDriverReference? = nil, portraits: ActivityBoxRacePortraits? = nil) {
            self.person = person
            self.archive = archive
            self.verifiedPrimo = verifiedPrimo
            self.portraits = portraits
        }
    }

    public static func match(in race: LiveRace, track: RaceTrack, origin: LiveTimingOrigin, links: LiveBoardLinks,
                             identity: Identity, publicBoard: Bool = false) -> LiveDriver? {
        let matches = race.drivers.filter { driver in
            if track == .primo {
                guard let verifiedPrimo = identity.verifiedPrimo else { return false }
                return PrimoLiveDriverReference(raceID: race.id, driverID: driver.id) == verifiedPrimo
            }
            if origin == .activityBox, let person = ActivityBoxPilotIdentity.id(identity.person) {
                if let id = ActivityBoxPilotIdentity.id(driver.activityBoxPersonID) { return id == person }
                if let name = driver.name, let portraits = identity.portraits, portraits.track == track,
                   let ranked = portraits.pilot(name: name, kart: driver.kart, bestLap: driver.bestLap) {
                    return ranked.id == person
                }
            }
            guard let archive = identity.archive, archive.track == track else { return false }
            if origin == .activityBox || (track == .drive && !publicBoard) {
                return links.pilot(for: driver, in: race.id)?.reference == archive
            }
            return driver.archiveReference(on: track) == archive
        }
        guard matches.count == 1, let row = matches.first else { return nil }
        return DriverDisplayTarget(driver: row, race: race, origin: origin).resolve(race, origin: origin)
    }
}

public struct LiveHeat: Equatable, Sendable {
    private let id: String?
    private let name: String
    private let start: Date?

    public init(_ race: LiveRace) {
        id = race.id
        name = race.id == nil ? race.name : ""
        start = race.id == nil ? race.startedAt : nil
    }
}

public struct LiveLapEstimates: Sendable {
    private struct Lap: Equatable, Sendable {
        let kart: String?
        let number: Int?
    }

    private var heat: LiveHeat?
    private var laps: [String: Lap] = [:]
    public private(set) var initialLapStarts: [String: Date] = [:]
    public private(set) var typicalLapDuration: TimeInterval?

    public init() {}

    public mutating func update(_ snapshot: LiveRace, at receivedAt: Date) {
        guard snapshot.supportsLapProgress(at: receivedAt) else {
            self = Self()
            return
        }
        let key = LiveHeat(snapshot)
        if heat != key { self = Self() }
        heat = key
        let durations = snapshot.drivers.compactMap(\.estimatedLapDuration).sorted()
        typicalLapDuration = durations.isEmpty ? nil : durations[durations.count / 2]
        let driversNeedingEstimates = snapshot.drivers.filter { $0.lapStartedAt == nil }
        var starts: [String: Date] = [:]
        var next: [String: Lap] = [:]
        let raceTime: TimeInterval?
        if case .elapsed(let seconds) = snapshot.progress {
            raceTime = TimeInterval(seconds)
        } else {
            raceTime = snapshot.startedAt.map { receivedAt.timeIntervalSince($0) }
        }
        for driver in driversNeedingEstimates {
            let lap = Lap(kart: driver.kart, number: driver.laps)
            next[driver.id] = lap
            if let previous = laps[driver.id] {
                starts[driver.id] = previous == lap ? initialLapStarts[driver.id] : receivedAt
                if starts[driver.id] != nil { continue }
            }
            guard let duration = driver.estimatedLapDuration ?? typicalLapDuration else { continue }
            let pastLaps = Double(driver.laps ?? 0) * duration
            let offset = max(0, (raceTime ?? 0) - pastLaps).truncatingRemainder(dividingBy: duration)
            starts[driver.id] = receivedAt.addingTimeInterval(-offset)
        }
        laps = next
        initialLapStarts = starts
    }
}

extension LiveRace {
    public var fastestLap: Int? { drivers.compactMap(\.bestLap).filter { $0 > 0 }.min() }

    static func withIntervals(_ rows: [LiveDriver]) -> [LiveDriver] {
        guard let leader = rows.first, leader.position == 1, let leaderLaps = leader.laps, leaderLaps > 0 else { return rows }
        let positions = Dictionary(grouping: rows.compactMap(\.position), by: { $0 })
        guard positions[1]?.count == 1 else { return rows }
        var result = rows
        for index in rows.indices.dropFirst() {
            let current = rows[index]
            let previous = rows[index - 1]
            guard current.interval == nil, let position = current.position, previous.position == position - 1,
                  positions[position]?.count == 1, positions[position - 1]?.count == 1,
                  current.laps == leaderLaps, previous.laps == leaderLaps,
                  case .milliseconds(let leaderGap) = current.leaderGap else { continue }
            let previousGap: Int
            if previous.position == 1, previous.leaderGap == nil {
                previousGap = 0
            } else if case .milliseconds(let time) = previous.leaderGap {
                previousGap = time
            } else {
                continue
            }
            if leaderGap >= previousGap { result[index].interval = .milliseconds(leaderGap - previousGap) }
        }
        return result
    }
}
