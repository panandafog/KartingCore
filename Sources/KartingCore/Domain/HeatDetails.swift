import Foundation

public struct HeatDetails: Sendable {
    public var sourceURL: URL?
    public var title: String?
    public var startedAt: Date?
    public var metadata: [ResultFact] = []
    public var highlights: [ResultFact] = []
    public var lapDataUnavailable = false
    public var drivers: [DriverResult] = []
    public var pits: [PitVisitResult] = []
    public var kartChanges: [KartChangeResult] = []

    public init(sourceURL: URL? = nil, title: String? = nil, startedAt: Date? = nil,
                metadata: [ResultFact] = [], highlights: [ResultFact] = [], lapDataUnavailable: Bool = false,
                drivers: [DriverResult] = [], pits: [PitVisitResult] = [],
                kartChanges: [KartChangeResult] = []) {
        self.sourceURL = sourceURL
        self.title = title
        self.startedAt = startedAt
        self.metadata = metadata
        self.highlights = highlights
        self.lapDataUnavailable = lapDataUnavailable
        self.drivers = drivers
        self.pits = pits
        self.kartChanges = kartChanges
    }

    public var fastestDriver: DriverResult? {
        drivers.filter { ArchiveTime.milliseconds($0.bestLap) != nil }.min {
            (ArchiveTime.milliseconds($0.bestLap) ?? Int.max) < (ArchiveTime.milliseconds($1.bestLap) ?? Int.max)
        }
    }
}

public struct DriverResult: Identifiable, Sendable {
    public let id: Int
    public let position: String?
    /// Empty for a kart-only classification. Keep presentation labels out of identity matching.
    public let name: String
    public var publishedName: String? { name.isEmpty ? nil : name }
    public let kart: String?
    public let laps: Int?
    public let bestLap: String?
    public var bestLapNumber: Int?
    public var bestLapKart: String?
    public var leaderGap: String?
    public var crew: String?
    public var nickname: String?
    public var profile: TimingProfileReference?
    public var activityBoxPersonID: String?
    public var kartProfile: TimingProfileReference?
    public var facts: [ResultFact] = []
    public var stints: [StintResult] = []
    public var lapResults: [LapResult] = []

    public init(id: Int, position: String?, name: String, kart: String?, laps: Int?, bestLap: String?,
                bestLapNumber: Int? = nil, bestLapKart: String? = nil, leaderGap: String? = nil,
                crew: String? = nil, nickname: String? = nil, profile: TimingProfileReference? = nil,
                activityBoxPersonID: String? = nil, kartProfile: TimingProfileReference? = nil,
                facts: [ResultFact] = [], stints: [StintResult] = [], lapResults: [LapResult] = []) {
        self.id = id
        self.position = position
        self.name = name
        self.kart = kart
        self.laps = laps
        self.bestLap = bestLap
        self.bestLapNumber = bestLapNumber
        self.bestLapKart = bestLapKart
        self.leaderGap = leaderGap
        self.crew = crew
        self.nickname = nickname
        self.profile = profile
        self.activityBoxPersonID = activityBoxPersonID
        self.kartProfile = kartProfile
        self.facts = facts
        self.stints = stints
        self.lapResults = lapResults
    }

    public var kartForBestLap: String? { bestLapKart ?? kart }
}

public struct ResultFact: Identifiable, Sendable {
    public var id: String { label }
    public let label: String
    public let value: String
    public var comparison: String?

    public init(label: String, value: String, comparison: String? = nil) {
        self.label = label
        self.value = value
        self.comparison = comparison
    }
}

public struct StintResult: Identifiable, Sendable {
    public var id: Int { number }
    public let number: Int
    public var facts: [ResultFact] = []

    public init(number: Int, facts: [ResultFact] = []) {
        self.number = number
        self.facts = facts
    }
}

public struct LapResult: Identifiable, Sendable {
    public let id: Int
    public let number: Int?
    public let time: Int?
    public var position: String?
    public var raceLap: Int?
    public var gap: String?
    public var interval: String?
    public var stint: Int?
    public var sectors: [Int?] = []
    public var recordedAt: Date?
    public var labels: [String] = []
    public var isPaceLap = true
    public var countsForRace = true
    public var underYellow = false

    public init(id: Int, number: Int?, time: Int?, position: String? = nil, raceLap: Int? = nil,
                gap: String? = nil, interval: String? = nil, stint: Int? = nil, sectors: [Int?] = [],
                recordedAt: Date? = nil, labels: [String] = [], isPaceLap: Bool = true,
                countsForRace: Bool = true) {
        self.id = id
        self.number = number
        self.time = time
        self.position = position
        self.raceLap = raceLap
        self.gap = gap
        self.interval = interval
        self.stint = stint
        self.sectors = sectors
        self.recordedAt = recordedAt
        self.labels = labels
        self.isPaceLap = isPaceLap
        self.countsForRace = countsForRace
    }
}

public struct PitVisitResult: Identifiable, Sendable {
    public let id: Int
    public let lap: Int
    public let time: String?
    public let driverID: Int?
    public let driver: String?
    public let change: String?
    public let pitlane: String?

    public init(id: Int, lap: Int, time: String?, driverID: Int?, driver: String?, change: String?,
                pitlane: String?) {
        self.id = id
        self.lap = lap
        self.time = time
        self.driverID = driverID
        self.driver = driver
        self.change = change
        self.pitlane = pitlane
    }
}

public struct KartChangeResult: Identifiable, Codable, Sendable {
    public let id: Int
    public let driver: String?
    public let previousKart: String
    public let nextKart: String
    public let lap: Int
    public let receivedAt: Date

    public init(id: Int, driver: String?, previousKart: String, nextKart: String, lap: Int, receivedAt: Date) {
        self.id = id
        self.driver = driver
        self.previousKart = previousKart
        self.nextKart = nextKart
        self.lap = lap
        self.receivedAt = receivedAt
    }
}
