import Foundation

public struct ActivityBoxAccount: Sendable {
    public let profile: ActivityBoxProfile
    public let races: [ActivityBoxRaceSummary]
    public let historyUnavailable: Bool
    public let raceLicenseQR: String?
    public let raceLicenseSignInCode: String?

    public init(profile: ActivityBoxProfile, races: [ActivityBoxRaceSummary], historyUnavailable: Bool,
                raceLicenseQR: String?, raceLicenseSignInCode: String?) {
        self.profile = profile
        self.races = races
        self.historyUnavailable = historyUnavailable
        self.raceLicenseQR = raceLicenseQR
        self.raceLicenseSignInCode = raceLicenseSignInCode
    }
}

public struct ActivityBoxProfile: Codable, Sendable {
    public let personId: String
    public let allowEdit: Bool?
    public let alias: String?
    public let firstName: String?
    public let name: String?
    public let bestTime: String?
    public let finishedRaces: Int?
    public let firstPlaces: Int?
    public let secondPlaces: Int?
    public let thirdPlaces: Int?
    public let memberSince: String?
    public let latestRace: String?
    public let memberships: [ActivityBoxMembership]?

    public init(personId: String, allowEdit: Bool?, alias: String?,
                firstName: String?, name: String?, bestTime: String?,
                finishedRaces: Int?, firstPlaces: Int?, secondPlaces: Int?,
                thirdPlaces: Int?, memberSince: String?, latestRace: String?,
                memberships: [ActivityBoxMembership]?) {
        self.personId = personId
        self.allowEdit = allowEdit
        self.alias = alias
        self.firstName = firstName
        self.name = name
        self.bestTime = bestTime
        self.finishedRaces = finishedRaces
        self.firstPlaces = firstPlaces
        self.secondPlaces = secondPlaces
        self.thirdPlaces = thirdPlaces
        self.memberSince = memberSince
        self.latestRace = latestRace
        self.memberships = memberships
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = try fields.decode(ActivityBoxPilotIdentity.PersonID.self, forKey: .personId).value else {
            throw DecodingError.dataCorruptedError(forKey: .personId, in: fields, debugDescription: "Invalid profile identifier")
        }
        personId = id
        allowEdit = try fields.decodeIfPresent(Bool.self, forKey: .allowEdit)
        alias = try fields.decodeIfPresent(String.self, forKey: .alias)
        firstName = try fields.decodeIfPresent(String.self, forKey: .firstName)
        name = try fields.decodeIfPresent(String.self, forKey: .name)
        bestTime = try fields.decodeIfPresent(String.self, forKey: .bestTime)
        finishedRaces = try fields.decodeIfPresent(Int.self, forKey: .finishedRaces)
        firstPlaces = try fields.decodeIfPresent(Int.self, forKey: .firstPlaces)
        secondPlaces = try fields.decodeIfPresent(Int.self, forKey: .secondPlaces)
        thirdPlaces = try fields.decodeIfPresent(Int.self, forKey: .thirdPlaces)
        memberSince = try fields.decodeIfPresent(String.self, forKey: .memberSince)
        latestRace = try fields.decodeIfPresent(String.self, forKey: .latestRace)
        memberships = try fields.decodeIfPresent([ActivityBoxMembership].self, forKey: .memberships)
    }

    public var memberSinceDate: Date? { ActivityBoxDate.parse(memberSince) }
    public var latestRaceDate: Date? { ActivityBoxDate.parse(latestRace) }

    public var displayAlias: String? {
        guard let alias = alias?.trimmingCharacters(in: .whitespacesAndNewlines),
              !alias.isEmpty, alias != displayName else { return nil }
        return alias
    }

    public var displayName: String {
        let givenName = firstName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let suppliedName = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !givenName.isEmpty && (suppliedName == givenName || suppliedName.hasPrefix("\(givenName) ")) { return suppliedName }
        let fullName = [givenName, suppliedName]
            .filter { !$0.isEmpty }.joined(separator: " ")
        if !fullName.isEmpty { return fullName }
        if let alias = alias?.trimmingCharacters(in: .whitespacesAndNewlines), !alias.isEmpty { return alias }
        return archiveText("Профиль Activity Box")
    }
}

public struct ActivityBoxMembership: Codable, Sendable {
    public let name: String?
    public let expires: String?

    public init(name: String?, expires: String?) {
        self.name = name
        self.expires = expires
    }

    public var expiration: Date? { ActivityBoxDate.parse(expires) }
}

public enum ActivityBoxDeviceKind: Int, Codable, Sendable {
    case phone = 1
    case tablet = 2
}
