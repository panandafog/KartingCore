import Foundation

public struct RankingSettings: Decodable {
    public struct RaceResource: Decodable {
        public let id: String
        public let resourceId: ActivityBoxPilotIdentity.PersonID?
    }

    public struct Resource: Decodable {
        public struct ScoreGroup: Decodable { public let id: String }

        public let id: String
        public let scoregroups: [ScoreGroup]?

        public var rankingQueries: [[URLQueryItem]] {
            let base = [URLQueryItem(name: "rscId", value: id)]
            let groups = Set((scoregroups ?? []).map(\.id)).filter { !$0.isEmpty }.sorted()
            return groups.isEmpty ? [base] : groups.map { base + [URLQueryItem(name: "scgId", value: $0)] }
        }
    }

    public let resources: [Resource]

    public static func dateParameters(_ dates: ClosedRange<Date>) -> [URLQueryItem] {
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return [
            URLQueryItem(name: "startDate", value: dates.lowerBound.formatted(format)),
            URLQueryItem(name: "endDate", value: dates.upperBound.formatted(format))
        ]
    }

    public func defaultQuery() throws -> [URLQueryItem] {
        guard let resource = resources.first, !resource.id.isEmpty else { throw ActivityBoxAccountError.unavailable }
        var query = [URLQueryItem(name: "rscId", value: resource.id)]
        if let group = resource.scoregroups?.first {
            query.append(URLQueryItem(name: "scgId", value: group.id))
        }
        return query
    }

    public func resource(matching id: String?) -> Resource? {
        let configured = resources.filter { !$0.id.isEmpty }
        if let id { return configured.first { $0.id == id } }
        return configured.count == 1 ? configured.first : nil
    }

}

public extension ActivityBoxPilotIdentity {
    static func portraitQuery(for personID: String) throws -> [URLQueryItem] {
        guard let personID = id(personID) else { throw ActivityBoxAccountError.unavailable }
        return [URLQueryItem(name: "personId", value: personID),
                URLQueryItem(name: "width", value: "256"), URLQueryItem(name: "height", value: "256")]
    }
}
