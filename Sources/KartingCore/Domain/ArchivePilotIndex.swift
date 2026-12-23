import Foundation

public struct ArchivePilotIndex: Codable, Sendable {
    public init() {}

    public struct Entry: Identifiable, Codable, Sendable {
        public var pilot: Pilot
        public var names: Set<String>
        public var lastSeen: Date?

        public var id: TimingProfileReference { pilot.reference }
    }

    public private(set) var indexedHeatIDs: Set<Int> = []
    private var entries: [TimingProfileReference: Entry] = [:]
    public var nextCursor: Int?
    public var hasScannedLatest = false

    public mutating func record(_ pilots: [Pilot], in heat: HeatSummary) {
        guard indexedHeatIDs.insert(heat.id).inserted else { return }
        let date = ArchiveTime.date("\(heat.date) \(heat.time)", format: "dd.MM.yyyy HH:mm")
        merge(pilots, seenAt: date)
    }

    public mutating func seed(_ pilots: [Pilot]) {
        merge(pilots, seenAt: nil)
    }

    private mutating func merge(_ pilots: [Pilot], seenAt date: Date?) {
        for pilot in pilots {
            let names = Set([pilot.name, pilot.nickname].compactMap { $0 })
            if var entry = entries[pilot.reference] {
                entry.names.formUnion(names)
                if let date, (entry.lastSeen ?? .distantPast) < date {
                    entry.pilot = pilot
                    entry.lastSeen = date
                }
                entries[pilot.reference] = entry
            } else {
                entries[pilot.reference] = Entry(pilot: pilot, names: names, lastSeen: date)
            }
        }
    }

    public func matches(_ text: String, includeAll: Bool = false) -> [Entry] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard includeAll || !query.isEmpty else { return [] }
        return entries.values.filter { entry in
            query.isEmpty || String(entry.id.id) == query || entry.names.contains { $0.localizedStandardContains(query) }
        }.sorted { first, second in
            let order = (first.pilot.name ?? "").localizedStandardCompare(second.pilot.name ?? "")
            return order == .orderedSame ? first.id.id < second.id.id : order == .orderedAscending
        }
    }
}
