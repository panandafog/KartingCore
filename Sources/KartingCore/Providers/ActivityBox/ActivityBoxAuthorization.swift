import Foundation

public enum ActivityBoxPlatform: String, Sendable {
    case apple = "1"
    case android = "2"
}

extension ActivityBoxSession {
    public func deviceCall(_ device: ActivityBoxDeviceKind, platform: ActivityBoxPlatform) throws -> ActivityBoxCall {
        let agent = platform == .apple ? "Karting SPb / iOS" : "Karting SPb / Android"
        return try call("device.token", method: "GET", query: [
            .init(name: "os", value: platform.rawValue), .init(name: "kind", value: String(device.rawValue)),
            .init(name: "locale", value: "ru"), .init(name: "userAgent", value: agent)
        ])
    }

    public func registering(device: ActivityBoxDeviceKind, response: Data) throws -> Self {
        let token = try JSONDecoder().decode(String.self, from: response).trimmingCharacters(in: .whitespacesAndNewlines)
        guard deviceToken == nil, Self.validHeader(token) else { throw ActivityBoxAccountError.unavailable }
        var result = self
        result.deviceToken = token
        result.deviceKind = device
        result.fallbackTag = UUID()
        return result
    }

    public static func normalizedEmail(_ email: String) -> String? {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.count <= 254, address.range(of: #"\A[^\s@]+@[^\s@]+\.[^\s@]+\z"#, options: .regularExpression) != nil else { return nil }
        return address
    }

    public static func normalizedCode(_ code: String) throws -> String {
        let input = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard input.range(of: #"\A[a-z0-9]{4,32}\z"#, options: .regularExpression) != nil else {
            throw ActivityBoxAccountError.invalidCode
        }
        return input
    }

    public enum Login: Sendable {
        case email(String)
        case code(String)
    }

    private var fallbackTagValue: String { (fallbackTag ?? UUID()).uuidString.lowercased() }

    public var raceLicenseQuery: [URLQueryItem] {
        [URLQueryItem(name: "fallbackTag", value: fallbackTagValue)]
    }

    public func loginCall(_ login: Login) throws -> ActivityBoxCall {
        struct Input: Encodable {
            let userInput: String
            let fallbackTag: String
        }
        guard deviceToken != nil else { throw ActivityBoxAccountError.signInRequired }
        let query: URLQueryItem
        let input: String
        switch login {
        case .email(let email):
            guard let address = Self.normalizedEmail(email) else { throw ActivityBoxAccountError.invalidEmail }
            input = address
            query = .init(name: "locale", value: "ru")
        case .code(let code):
            input = try Self.normalizedCode(code)
            query = .init(name: "defaultTemplate", value: "true")
        }
        let body = Input(userInput: input, fallbackTag: fallbackTagValue)
        return try call("login.basicLogin", method: "POST", query: [query], body: JSONEncoder().encode(body))
    }

    public static func verifyCodeRequest(_ data: Data) throws {
        guard try !JSONDecoder().decode(Confirmation.self, from: data).loggedIn else { throw ActivityBoxAccountError.unavailable }
    }

    public func authorized(response: Data, code: String, email: String?, renewing previous: Self? = nil) throws -> Self {
        guard deviceToken != nil, previous == nil || previous?.venue == venue else { throw ActivityBoxAccountError.unavailable }
        let confirmation = try JSONDecoder().decode(Confirmation.self, from: response)
        guard confirmation.loggedIn else { throw ActivityBoxAccountError.invalidCode }
        var result = self
        result.authorizationID = previous?.authorizationID ?? UUID()
        result.tokenGeneration = UUID()
        if let email {
            guard let address = Self.normalizedEmail(email) else { throw ActivityBoxAccountError.invalidEmail }
            result.signInAddress = .init(email: address, verifiedAt: .now)
            result.scannedCode = nil
        } else {
            result.signInAddress = previous?.signInAddress
            result.scannedCode = try Self.normalizedCode(code)
        }
        result.setLicenseTag(confirmation.tag, loginCode: confirmation.loginCode, credential: code)
        return result
    }

    private mutating func setLicenseTag(_ tag: String?, loginCode: String?, credential: String?) {
        guard let tag, Self.validRaceLicenseTag(tag),
              tag.lowercased() != loginCode?.lowercased(),
              tag.lowercased() != credential?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            raceLicenseTag = nil
            shortTagConfirmed = nil
            return
        }
        raceLicenseTag = tag
        shortTagConfirmed = UUID(uuidString: tag) == nil ? true : nil
        fallbackTag = nil
    }

    public mutating func recoverRaceLicense(from status: RaceLicenseStatus, code: String? = nil) -> Bool {
        guard deviceToken != nil, raceLicenseQR == nil, let tag = status.verifiedTag else { return false }
        setLicenseTag(tag, loginCode: status.loginCode, credential: scannedCode ?? code)
        return raceLicenseQR != nil
    }

    public mutating func copyRaceLicense(from current: Self) {
        guard matchesAuthorization(current) else { return }
        raceLicenseTag = current.raceLicenseTag
        shortTagConfirmed = current.shortTagConfirmed
        fallbackTag = current.fallbackTag
    }

    private struct Confirmation: Decodable {
        let loggedIn: Bool
        let tag: String?
        let loginCode: String?

        private enum CodingKeys: String, CodingKey { case loggedIn, tag, loginCode }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            loggedIn = try values.decode(Bool.self, forKey: .loggedIn)
            tag = try? values.decode(String.self, forKey: .tag)
            loginCode = try? values.decode(String.self, forKey: .loginCode)
        }
    }
}

extension ActivityBoxSession {
    public struct RaceLicenseStatus: Decodable {
        let hasPerson: Bool
        private let tag: String?
        fileprivate let loginCode: String?

        public var verifiedTag: String? {
            guard hasPerson, let tag, ActivityBoxSession.validRaceLicenseTag(tag) else { return nil }
            return tag
        }
    }

    public static func profileEmail(in data: Data) -> String? {
        guard let profile = try? JSONDecoder().decode(ProfileEmail.self, from: data), profile.personId != nil else { return nil }
        return profile.addresses.lazy.compactMap(normalizedEmail).first
    }

    private struct ProfileEmail: Decodable {
        let personId: String?
        let addresses: [String]

        private enum CodingKeys: String, CodingKey {
            case personId, legacyPersonId = "PersonId"
            case email, emailAddress, legacyEmail = "Email", legacyEmailAddress = "EmailAddress"
        }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let personKeys: [CodingKeys] = [.personId, .legacyPersonId]
            personId = personKeys.lazy.compactMap { key in
                (try? values.decode(ActivityBoxPilotIdentity.PersonID.self, forKey: key))?.value
            }.first
            let emailKeys: [CodingKeys] = [.email, .emailAddress, .legacyEmail, .legacyEmailAddress]
            addresses = emailKeys.compactMap { try? values.decode(String.self, forKey: $0) }
        }
    }
}
