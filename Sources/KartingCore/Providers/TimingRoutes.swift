import Foundation

/// A heat ID only has meaning within its original archive. Drive's pilot histories
/// link to the public archive even though its club history comes from Kart Chrono.
public enum HeatArchive: Sendable {
    case kartChrono, timing, kartCenter

    public var source: DataSource {
        switch self {
        case .kartChrono: .kartChronoArchive
        case .timing: .publicArchive
        case .kartCenter: .kartCenterArchive
        }
    }
}

public extension RaceTrack {
    var historyArchive: HeatArchive {
        switch self {
        case .drive: .kartChrono
        case .primo: .kartCenter
        default: .timing
        }
    }

    var catalogArchive: HeatArchive { self == .primo ? .kartCenter : .timing }

    func archive(for heat: HeatSummary) -> HeatArchive {
        if self == .drive && heat.source == .kartChronoArchive { return .kartChrono }
        return catalogArchive
    }
}

public enum TimingRoutes {
    public static let kartChronoArchive = URL(string: "https://rodeodrive.kartchrono.com/archive/")!
    public static let publicOrigin = "https://timing.batyrshin.name"
    public static let publicSocket = URL(string: "wss://timing.batyrshin.name/ws")!

    public static func kartChronoResults(_ id: Int) -> URL {
        kartChronoArchive.appending(queryItems: [URLQueryItem(name: "runId", value: String(id))])
    }

    public static func results(on track: RaceTrack, id: Int) -> URL {
        TimingArchiveParser.archiveURL(for: track).appending(path: String(id))
    }

    public static func subscription(for track: RaceTrack) -> String {
        "listen track:\(track.rawValue)"
    }
}

public struct LiveFeedPlan: Sendable {
    public enum Feed: String, Sendable {
        case activityBox, publicBoard, kartChrono, apex
    }

    public let primary: Feed
    public let fallback: Feed?
    public static let firstSnapshotTimeout = 10

    public init(track: RaceTrack, preferActivityBox: Bool, supportsKartChronoLive: Bool) {
        if track.usesActivityBox && preferActivityBox {
            primary = .activityBox
            fallback = .publicBoard
        } else {
            switch track {
            case .drive where supportsKartChronoLive: primary = .kartChrono
            case .primo: primary = .apex
            default: primary = .publicBoard
            }
            fallback = nil
        }
    }
}
