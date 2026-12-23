import Foundation

public struct TimingProfileReference: Hashable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case driver = "drivers"
        case kart = "karts"
    }

    public let track: RaceTrack
    public let kind: Kind
    public let id: Int

    public init?(track: RaceTrack, kind: Kind, id: Int) {
        guard id > 0 else { return nil }
        self.track = track
        self.kind = kind
        self.id = id
    }
}

public struct Pilot: Identifiable, Equatable, Codable, Sendable {
    public let reference: TimingProfileReference
    public var name: String?
    public var nickname: String?

    public init(reference: TimingProfileReference, name: String? = nil, nickname: String? = nil) {
        self.reference = reference
        self.name = name
        self.nickname = nickname
    }

    public var id: TimingProfileReference { reference }
}

public struct PilotRanking: Identifiable, Sendable {
    public let pilot: Pilot
    public let bestLap: Int

    public init(pilot: Pilot, bestLap: Int) {
        self.pilot = pilot
        self.bestLap = bestLap
    }

    public var id: TimingProfileReference { pilot.id }
}

public enum TimingPeriod: String, CaseIterable, Identifiable, Sendable {
    case day = "1d"
    case week = "7d"
    case fortnight = "14d"

    public var id: Self { self }
    public var days: Int {
        switch self {
        case .day: 1
        case .week: 7
        case .fortnight: 14
        }
    }
}

public struct TimingRankingScope: Hashable, Sendable {
    public let track: RaceTrack
    public let period: TimingPeriod

    public init(track: RaceTrack, period: TimingPeriod) {
        self.track = track
        self.period = period
    }
}

public struct KartRanking: Identifiable, Sendable {
    public let id: TimingProfileReference
    public let bestLap: Int
    public var sample: KartLapSample?

    public init(id: TimingProfileReference, bestLap: Int, sample: KartLapSample? = nil) {
        self.id = id
        self.bestLap = bestLap
        self.sample = sample
    }
}

public struct KartLapSample: Sendable {
    public let results: [TimingProfileResult]
    public let driverResults: [TimingProfileResult]
    public let heatCount: Int
    public let averageLap: Int?

    public init(results: [TimingProfileResult]) {
        driverResults = results.filter { $0.counterpart?.kind == .driver && $0.lapTime > 0 }
        let bestByHeat = Dictionary(results.map { ($0.heat.id, $0) }, uniquingKeysWith: { $0.lapTime <= $1.lapTime ? $0 : $1 })
        self.results = bestByHeat.values.sorted { $0.heat.id < $1.heat.id }
        heatCount = bestByHeat.count
        let total = bestByHeat.values.reduce(0.0) { $0 + Double($1.lapTime) }
        averageLap = bestByHeat.isEmpty ? nil : Int(exactly: (total / Double(heatCount)).rounded())
    }
}

public struct TimingProfile: Sendable {
    public let name: String
    public let lapCount: Int?
    public let heatCount: Int?
    public let results: [TimingProfileResult]
    public var activityDays: [Date] = []

    public init(name: String, lapCount: Int?, heatCount: Int?, results: [TimingProfileResult],
                activityDays: [Date] = []) {
        self.name = name
        self.lapCount = lapCount
        self.heatCount = heatCount
        self.results = results
        self.activityDays = activityDays
    }

    public var bestLap: Int? { results.map(\.lapTime).min() }
}

public struct TimingProfileResult: Identifiable, Sendable {
    public let id: Int
    public let heat: HeatSummary
    public let lapTime: Int
    public let date: Date?
    public let when: String
    public let counterpart: TimingProfileReference?
    public let counterpartName: String?

    public init(id: Int, heat: HeatSummary, lapTime: Int, date: Date?, when: String,
                counterpart: TimingProfileReference?, counterpartName: String?) {
        self.id = id
        self.heat = heat
        self.lapTime = lapTime
        self.date = date
        self.when = when
        self.counterpart = counterpart
        self.counterpartName = counterpartName
    }
}
