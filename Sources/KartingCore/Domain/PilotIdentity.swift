import Foundation

public struct ActivityBoxFavoritePilot: Equatable, Codable, Identifiable, Sendable {
    public let track: RaceTrack
    public let id: String
    public let name: String

    public init(track: RaceTrack, id: String, name: String) {
        self.track = track
        self.id = id
        self.name = name
    }
}

public struct PilotLink: Equatable, Codable, Sendable {
    public let archive: Pilot
    public let activityBox: ActivityBoxFavoritePilot

    public init(archive: Pilot, activityBox: ActivityBoxFavoritePilot) {
        self.archive = archive
        self.activityBox = activityBox
    }

    /// Reject conflicts in either direction before accepting even the first pair.
    public static func confirmed(_ pairs: [Self], on track: RaceTrack, excluding existing: [Self] = []) -> [Self] {
        let candidates = pairs.filter {
            $0.archive.reference.track == track && $0.archive.reference.kind == .driver && $0.activityBox.track == track
                && ActivityBoxPilotIdentity.id($0.activityBox.id) == $0.activityBox.id
        }
        let byDriver = Dictionary(grouping: candidates, by: \.archive.reference).mapValues { Set($0.map(\.activityBox.id)) }
        let byPerson = Dictionary(grouping: candidates, by: \.activityBox.id).mapValues { Set($0.map(\.archive.reference)) }
        var drivers = Set(existing.map(\.archive.reference))
        var people = Set(existing.filter { $0.activityBox.track == track }.map(\.activityBox.id))
        return candidates.filter {
            let driver = $0.archive.reference
            let person = $0.activityBox.id
            guard byDriver[driver]?.count == 1, byPerson[person]?.count == 1,
                  !drivers.contains(driver), !people.contains(person) else { return false }
            drivers.insert(driver)
            people.insert(person)
            return true
        }
    }
}

public struct PilotIdentity: Identifiable, Sendable {
    public let archive: Pilot?
    public let activityBox: ActivityBoxFavoritePilot?

    public init(archive: Pilot?, activityBox: ActivityBoxFavoritePilot?) {
        self.archive = archive
        self.activityBox = archive == nil || archive?.reference.track == activityBox?.track ? activityBox : nil
    }

    public var id: String {
        if let archive { return "archive:\(archive.reference.track.rawValue):\(archive.reference.id)" }
        return "activity-box:\(activityBox?.track.rawValue ?? ""):\(activityBox?.id ?? "")"
    }

    public func matches(_ text: String) -> Bool {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || [activityBox?.name, archive?.name, archive?.nickname].contains {
            $0?.localizedStandardContains(query) == true
        } || archive?.reference.id.description == query || activityBox?.id == query
    }

    public static func unified(on track: RaceTrack, archive: [Pilot], members: [ActivityBoxFavoritePilot],
                               links: [PilotLink]) -> [Self] {
        let pairs = PilotLink.confirmed(links, on: track)
        let persons = Dictionary(uniqueKeysWithValues: pairs.map { ($0.archive.reference, $0.activityBox) })
        let drivers = Dictionary(uniqueKeysWithValues: pairs.map { ($0.activityBox.id, $0.archive) })
        var seen = Set<String>()
        var result: [Self] = []
        for pilot in archive where pilot.reference.track == track && pilot.reference.kind == .driver {
            let row = Self(archive: pilot, activityBox: persons[pilot.reference])
            if seen.insert(row.id).inserted { result.append(row) }
        }
        for member in members where member.track == track && ActivityBoxPilotIdentity.id(member.id) == member.id {
            let row = Self(archive: drivers[member.id], activityBox: member)
            if seen.insert(row.id).inserted { result.append(row) }
        }
        return result
    }

    public static func ownArchive(on track: RaceTrack, signedIn: Bool, personID: String?,
                                  selected: Pilot?, links: [PilotLink]) -> Pilot? {
        guard signedIn else { return selected?.reference.track == track ? selected : nil }
        guard let id = ActivityBoxPilotIdentity.id(personID) else { return nil }
        return PilotLink.confirmed(links, on: track).first { $0.activityBox.id == id }?.archive
    }
}
