import Foundation

public struct LiveDriver: Identifiable, Hashable, Sendable {
    public let id: String
    public var position: Int?
    public var name: String?
    public var kart: String?
    public var laps: Int?
    public var lastLap: Int?
    public var bestLap: Int?
    public var leaderGap: LiveGap?
    public var interval: LiveGap?
    public var stint: LiveStint?
    public var kartModel: String?
    public var averageLap: Int?
    public var previousLap: Int?
    public var lapBeforePrevious: Int?
    public var currentLapTime: Int?
    public var sessionTime: Int?
    public var pitCount: Int?
    public var pitTime: Int?
    public var lapStartedAt: Date?
    public var activityBoxPersonID: String?
    // Unverified live field M. Never used for navigation or saved in observed races.
    public var diagnosticWebMemberID: String?

    public init(id: String, position: Int? = nil, name: String? = nil, kart: String? = nil, laps: Int? = nil,
                lastLap: Int? = nil, bestLap: Int? = nil, leaderGap: LiveGap? = nil, interval: LiveGap? = nil,
                stint: LiveStint? = nil, kartModel: String? = nil, averageLap: Int? = nil,
                previousLap: Int? = nil, lapBeforePrevious: Int? = nil, currentLapTime: Int? = nil,
                sessionTime: Int? = nil, pitCount: Int? = nil, pitTime: Int? = nil, lapStartedAt: Date? = nil,
                activityBoxPersonID: String? = nil, diagnosticWebMemberID: String? = nil) {
        self.id = id
        self.position = position
        self.name = name
        self.kart = kart
        self.laps = laps
        self.lastLap = lastLap
        self.bestLap = bestLap
        self.leaderGap = leaderGap
        self.interval = interval
        self.stint = stint
        self.kartModel = kartModel
        self.averageLap = averageLap
        self.previousLap = previousLap
        self.lapBeforePrevious = lapBeforePrevious
        self.currentLapTime = currentLapTime
        self.sessionTime = sessionTime
        self.pitCount = pitCount
        self.pitTime = pitTime
        self.lapStartedAt = lapStartedAt
        self.activityBoxPersonID = activityBoxPersonID
        self.diagnosticWebMemberID = diagnosticWebMemberID
    }

    public var estimatedLapDuration: TimeInterval? {
        let recent = [lastLap, previousLap, lapBeforePrevious].compactMap { $0 }.filter { $0 > 0 }
        let fallback = [averageLap, recent.first, bestLap].compactMap { $0 }.first { $0 > 0 }
        let typical = recent.count == 3 ? recent.sorted()[1] : fallback
        return typical.map { Double($0) / 1000 }
    }

    public func archiveReference(on track: RaceTrack) -> TimingProfileReference? {
        guard track != .primo, let id = Int(id) else { return nil }
        return TimingProfileReference(track: track, kind: .driver, id: id)
    }
}

public enum LiveGap: Hashable, Sendable {
    case milliseconds(Int)
    case laps(Int)
    case sectors(Int)
}

public struct LiveStint: Hashable, Sendable {
    public var number: Int?
    public var laps: Int?
    public var averageLap: Int?
    public var bestLap: Int?

    public init(number: Int? = nil, laps: Int? = nil, averageLap: Int? = nil, bestLap: Int? = nil) {
        self.number = number
        self.laps = laps
        self.averageLap = averageLap
        self.bestLap = bestLap
    }
}

public struct LiveRace: Equatable, Sendable {
    public enum Phase: String, Equatable, Sendable {
        case waiting, snapshot, running, warmup, paused, stopped, finished
    }

    public enum Progress: Equatable, Sendable {
        case elapsed(seconds: Int)
        case remainingTime(seconds: Int)
        case remainingLaps(Int, total: Int?)
    }

    public enum Ranking: Equatable, Sendable {
        case position, bestLap
    }

    public struct TimingUpdate {
        public let date: Date
        public let label: String
    }

    public var id: String?
    public let name: String
    public let drivers: [LiveDriver]
    public var flag: Phase?
    public var lastNewLap: Date?
    public var progress: Progress?
    public var progressObservedAt: Date?
    public var startedAt: Date?
    public var startReceivedAt: Date?
    // Per connection only. Never send this value to the provider as a race ID.
    var localStart: Date?
    public var rankingSlot: Date?
    public var lastPassingAt: Date?
    /// Time of the most recent passing if it was explicitly marked yellow.
    /// This describes a completed lap, not the current state of the track.
    public var yellowLapAt: Date?
    public var lastSessionAt: Date?
    public var ranking: Ranking?
    public var configuration: String?
    public var pitlaneKarts: [Int] = []

    public init(id: String? = nil, name: String, drivers: [LiveDriver], flag: Phase? = nil,
                lastNewLap: Date? = nil, progress: Progress? = nil, progressObservedAt: Date? = nil,
                startedAt: Date? = nil, startReceivedAt: Date? = nil, rankingSlot: Date? = nil,
                lastPassingAt: Date? = nil, yellowLapAt: Date? = nil, lastSessionAt: Date? = nil, ranking: Ranking? = nil,
                configuration: String? = nil, pitlaneKarts: [Int] = []) {
        self.id = id
        self.name = name
        self.drivers = drivers
        self.flag = flag
        self.lastNewLap = lastNewLap
        self.progress = progress
        self.progressObservedAt = progressObservedAt
        self.startedAt = startedAt
        self.startReceivedAt = startReceivedAt
        self.rankingSlot = rankingSlot
        self.lastPassingAt = lastPassingAt
        self.yellowLapAt = yellowLapAt
        self.lastSessionAt = lastSessionAt
        self.ranking = ranking
        self.configuration = configuration
        self.pitlaneKarts = pitlaneKarts
    }

    public var latestTiming: TimingUpdate? {
        if let lastPassingAt, lastSessionAt.map({ lastPassingAt >= $0 }) ?? true {
            return TimingUpdate(date: lastPassingAt, label: "Последняя отсечка")
        }
        if let lastSessionAt { return TimingUpdate(date: lastSessionAt, label: "Последняя запись сессии") }
        return lastNewLap.map { TimingUpdate(date: $0, label: "Круг получен") }
    }

    /// A reported race phase and the age of its timing are independent.
    public var timingExpiresAt: Date? {
        switch flag {
        case nil, .running, .warmup, .snapshot: latestTiming?.date.addingTimeInterval(180)
        case .waiting, .paused, .stopped, .finished: nil
        }
    }

    public func timingIsStale(at now: Date) -> Bool {
        timingExpiresAt.map { now >= $0 } ?? false
    }

    public func phase(at now: Date) -> Phase {
        if let flag { return flag }
        if let date = latestTiming?.date, now.timeIntervalSince(date) >= -5, !timingIsStale(at: now) { return .running }
        return drivers.isEmpty ? .waiting : .snapshot
    }

    public func supportsLapProgress(at now: Date) -> Bool {
        guard !timingIsStale(at: now) else { return false }
        let phase = phase(at: now)
        return phase == .running || (phase == .snapshot && latestTiming == nil && drivers.contains { $0.currentLapTime != nil })
    }

    public func progress(at date: Date) -> Progress? {
        guard let progress, let progressObservedAt else { return progress }
        let offset = Int(max(0, date.timeIntervalSince(progressObservedAt)))
        return switch progress {
        case .elapsed(let seconds): .elapsed(seconds: seconds + offset)
        case .remainingTime(let seconds): .remainingTime(seconds: max(0, seconds - offset))
        case .remainingLaps: progress
        }
    }
}

public func liveLapTime(_ milliseconds: Int) -> String {
    let seconds = milliseconds / 1000
    let remainder = milliseconds % 1000
    if seconds < 60 { return String(format: "%d.%03d", seconds, remainder) }
    return String(format: "%d:%02d.%03d", seconds / 60, seconds % 60, remainder)
}

public func liveTimestamp(_ milliseconds: Int?) -> Date? {
    guard let milliseconds, milliseconds > 0 else { return nil }
    return Date(timeIntervalSince1970: Double(milliseconds) / 1000)
}

public func sortLiveDrivers(_ drivers: [LiveDriver], mostLapsFirst: Bool = false) -> [LiveDriver] {
    drivers.sorted { first, second in
        let firstLaps = first.laps ?? 0
        let secondLaps = second.laps ?? 0
        if mostLapsFirst && firstLaps != secondLaps { return firstLaps > secondLaps }
        let firstPosition = first.position ?? Int.max
        let secondPosition = second.position ?? Int.max
        if firstPosition != secondPosition { return firstPosition < secondPosition }
        return first.id < second.id
    }
}

/// Correlate two independent feeds without treating either provider's row ID as the other's.
public struct LiveBoardLinks {
    private struct Key: Hashable {
        let name: String
        let kart: String
        let lap: Int

        init?(_ row: LiveDriver) {
            guard let name = row.name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !["", "-", "—", "–", "без имени"].contains(name),
                  let kart = ActivityBoxKartRecord.kartNumber(row.kart), let lap = row.bestLap, lap > 0 else { return nil }
            self.name = name
            self.kart = kart
            self.lap = lap
        }
    }

    private struct Match {
        let key: Key
        let pilot: Pilot
    }

    private var track: RaceTrack?
    private var raceID: String?
    private var matches: [String: Match] = [:]
    public private(set) var heatID: String?

    public init() {}
    public var count: Int { matches.count }

    public func pilot(for row: LiveDriver, in race: String?) -> Pilot? {
        guard raceID == race, let match = matches[row.id], let key = Key(row),
              match.key.name == key.name, match.key.kart == key.kart else { return nil }
        return match.pilot
    }

    public mutating func update(primary: LiveRace, secondary: LiveRace, track: RaceTrack) {
        guard let race = primary.id, let heat = secondary.id, (Int(heat) ?? 0) > 0, track != .primo,
              !primary.drivers.isEmpty else { self = Self(); return }
        if self.track != track || raceID != race || heatID != heat { self = Self() }
        let board = Dictionary(grouping: secondary.drivers, by: Key.init)
        let roster = Dictionary(grouping: primary.drivers, by: Key.init)
        var verified: [String: Match] = [:]
        for row in primary.drivers {
            guard let key = Key(row), roster[key]?.count == 1, let candidates = board[key], candidates.count == 1,
                  let driver = candidates.first, let reference = driver.archiveReference(on: track) else { continue }
            if heatID == nil, primary.drivers.count == 1 {
                if let count = row.laps, let other = driver.laps, count != other { continue }
                if let last = row.lastLap, let other = driver.lastLap, last != other { continue }
            }
            verified[row.id] = Match(key: key, pilot: Pilot(reference: reference, name: driver.name))
        }
        // The archive can still show the preceding heat when the club starts a new one.
        if heatID == nil {
            let required = min(2, primary.drivers.count)
            guard Set(verified.values.map(\.pilot.reference)).count >= required,
                  Set(verified.values.map(\.key.kart)).count >= required,
                  primary.drivers.count > 1 || secondary.drivers.count == 1 else { return }
            self.track = track
            raceID = race
            heatID = heat
        }
        // Keep a confirmed link while one feed is a lap ahead of the other.
        for row in primary.drivers where verified[row.id] == nil {
            guard let existing = matches[row.id], let key = Key(row), roster[key]?.count == 1, board[key] == nil,
                  pilot(for: row, in: race) != nil,
                  secondary.drivers.contains(where: {
                      $0.archiveReference(on: track) == existing.pilot.reference && Key($0)?.name == key.name && Key($0)?.kart == key.kart
                  }) else { continue }
            verified[row.id] = existing
        }
        matches = verified
        if matches.isEmpty { self = Self() }
    }
}
