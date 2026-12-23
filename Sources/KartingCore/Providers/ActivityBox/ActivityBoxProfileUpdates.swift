import Foundation

public struct ClubMessage: Codable, Sendable {
    public let title: String?
    public let date: String?
    public let text: String?
    public let isRead: Bool?

    public init(title: String?, date: String?, text: String?, isRead: Bool?) {
        self.title = title
        self.date = date
        self.text = text
        self.isRead = isRead
    }
}

public struct ClubMembershipStatus: Codable, Sendable {
    public let hasMembership: Bool

    public init(hasMembership: Bool) { self.hasMembership = hasMembership }
}

public struct ActivityBoxProfileFields: Codable, Equatable, Sendable {
    public var firstName: String
    public var name: String
    public var alias: String

    public init(_ profile: ActivityBoxProfile) {
        firstName = profile.firstName ?? ""
        name = profile.name ?? ""
        alias = profile.alias ?? ""
    }

    public var trimmed: Self {
        var result = self
        result.firstName = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.alias = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }
}

public enum ActivityBoxProfileChange: Sendable {
    case fields(ActivityBoxProfileFields)
    case photo(Data)
}

extension ActivityBoxProfile {
    public func permitsEditing(owner: String) -> Bool {
        allowEdit == true && personId == owner
    }
}

extension ActivityBoxSession {
    public func profileCall(_ change: ActivityBoxProfileChange) throws -> ActivityBoxCall {
        guard deviceToken != nil else { throw ActivityBoxAccountError.signInRequired }
        switch change {
        case .fields(let fields):
            return try call("person.setProfile", method: "POST", body: JSONEncoder().encode(fields.trimmed))
        case .photo(let jpeg):
            guard jpeg.starts(with: [0xff, 0xd8, 0xff]) else { throw ActivityBoxAccountError.unavailable }
            return try call("person.setPicture", method: "POST", body: jpeg, accept: "*/*")
        }
    }

    public static func validateProfileUpdate(_ response: Data) throws {
        if (try? JSONDecoder().decode(Bool.self, from: response)) == false {
            throw ActivityBoxAccountError.unavailable
        }
    }
}
