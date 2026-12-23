import Foundation

public struct ClubDashboardItem: Decodable, Sendable {
    public struct Schedule: Codable, Sendable {
        public struct Day: Codable, Sendable {
            public let day: String
            public let value: String?
            public let isCurrent: Bool?
        }
        public let closed: String?
        public let days: [Day]

        public init(closed: String?, days: [Day]) {
            self.closed = closed
            self.days = days
        }
    }

    public let schedule: Schedule?

    private enum CodingKeys: CodingKey { case kind, data }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try values.decodeIfPresent(Int.self, forKey: .kind)
        schedule = kind == 3 ? try values.decodeIfPresent(Schedule.self, forKey: .data) : nil
    }
}
