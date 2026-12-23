import Foundation

public struct RaceDay: Identifiable, Sendable {
    public let id: String
    public var heats: [HeatSummary] = []

    public init(id: String, heats: [HeatSummary] = []) {
        self.id = id
        self.heats = heats
    }
}

public struct HeatSummary: Identifiable, Sendable {
    public let id: Int
    public let name: String
    public let date: String
    public let time: String
    public let driverCount: Int?
    public var configuration: String?
    public var source: DataSource = .publicArchive

    public init(id: Int, name: String, date: String, time: String, driverCount: Int?,
                configuration: String? = nil, source: DataSource = .publicArchive) {
        self.id = id
        self.name = name
        self.date = date
        self.time = time
        self.driverCount = driverCount
        self.configuration = configuration
        self.source = source
    }
}

public struct ArchivePage: Sendable {
    public let days: [RaceDay]
    public var nextCursor: Int?

    public init(days: [RaceDay], nextCursor: Int? = nil, before cursor: Int? = nil) {
        self.days = days
        self.nextCursor = nextCursor.flatMap { next in
            guard next > 0, cursor.map({ next < $0 }) ?? true else { return nil }
            return next
        }
    }

    /// The boundary heat can appear on both pages. Keep the newer copy.
    public func appending(to previous: [RaceDay]) -> [RaceDay] {
        var merged = previous
        var seen = Set(previous.flatMap(\.heats).map(\.id))
        for day in days {
            let heats = day.heats.filter { seen.insert($0.id).inserted }
            guard !heats.isEmpty else { continue }
            if let index = merged.indices.last, merged[index].id == day.id {
                merged[index].heats.append(contentsOf: heats)
            } else {
                merged.append(RaceDay(id: day.id, heats: heats))
            }
        }
        return merged
    }
}

public enum RaceTrack: String, CaseIterable, Codable, Sendable {
    case drive
    case narvskaya
    case premium
    case pulkovo
    case revo
    case primo

    public var usesActivityBox: Bool {
        switch self {
        case .narvskaya, .premium, .pulkovo, .revo: true
        case .drive, .primo: false
        }
    }
}

public enum ArchiveError: LocalizedError {
    case server
    case format

    public var errorDescription: String? {
        switch self {
        case .server: archiveText("Архив заездов временно недоступен.")
        case .format: archiveText("Не удалось прочитать данные архива.")
        }
    }
}

public enum DataSource: Hashable, Sendable {
    case kartChronoArchive, kartChronoLive, publicArchive, publicLive
    case apexPhoto, apexMemberHistory, apexMemberStandings, apexMemberCard
    case apexLive, apexRecords, apexBestTimes, apexMemberProfile, primoMobile, kartCenterArchive
    case activityBoxProfile, activityBoxPhoto, activityBoxHistory, activityBoxProtocol, activityBoxRanking
    case activityBoxClub, activityBoxLive, activityBoxSaved, activityBoxCatalogue, onDevice
}

extension RaceTrack {
    public var archiveDataSource: DataSource { historyArchive.source }
    public var publicCatalogSource: DataSource { catalogArchive.source }
}
