import Foundation

public struct ActivityBoxSession: Codable, Equatable, Sendable {
    public struct Route: Codable, Equatable, Sendable {
        public let method: String
        public let url: String

        public init(method: String, url: String) {
            self.method = method
            self.url = url
        }
    }

    public struct SignInAddress: Codable, Equatable, Sendable {
        public let email: String
        public let verifiedAt: Date?

        public init(email: String, verifiedAt: Date?) {
            self.email = email
            self.verifiedAt = verifiedAt
        }
    }

    public let host: String
    public let venue: String
    public let accessToken: String
    public internal(set) var version: String
    public internal(set) var routes: [String: Route]
    public var deviceToken: String?
    public var authorizationID: UUID?
    public var signInAddress: SignInAddress?
    // The email challenge and confirmation must use the same fallback, even across a JNI round trip.
    // The fallback is a request parameter, never proof of a valid license.
    var fallbackTag: UUID?
    public var raceLicenseTag: String?
    // Older clients saved the login code as the tag. A cached UUID remains usable offline.
    var shortTagConfirmed: Bool?
    // QR logins have no verified email. Keep their code scoped to this session only.
    public var scannedCode: String?
    public var deviceKind: ActivityBoxDeviceKind?
    public var tokenGeneration: UUID?

    public init(host: String, venue: String, accessToken: String, version: String,
                routes: [String: Route], deviceToken: String? = nil) {
        self.host = host
        self.venue = venue
        self.accessToken = accessToken
        self.version = version
        self.routes = routes
        self.deviceToken = deviceToken
    }

    public var profileAction: String {
        routes["person.profileV2"] != nil ? "person.profileV2" : "person.profile"
    }

    public func matchesAuthorization(_ other: ActivityBoxSession) -> Bool {
        guard venue == other.venue, let deviceToken, let otherDeviceToken = other.deviceToken else { return false }
        if let authorizationID { return authorizationID == other.authorizationID }
        return other.authorizationID == nil && deviceToken == otherDeviceToken
    }

    public func matchesTokens(_ other: ActivityBoxSession) -> Bool {
        deviceToken == other.deviceToken && accessToken == other.accessToken && tokenGeneration == other.tokenGeneration
    }

    public var raceLicenseQR: String? {
        guard deviceToken != nil, let raceLicenseTag, Self.validRaceLicenseTag(raceLicenseTag),
              shortTagConfirmed == true || UUID(uuidString: raceLicenseTag) != nil,
              venue.range(of: #"\A[a-z0-9]+\z"#, options: .regularExpression) != nil else { return nil }
        return "https://smstim.in?[\"\(venue)\",\"\(raceLicenseTag)\"]"
    }

    public static func validRaceLicenseTag(_ value: String) -> Bool {
        UUID(uuidString: value) != nil || value.range(of: #"\A[a-zA-Z0-9]{8,32}\z"#, options: .regularExpression) != nil
    }

    public static func validHost(_ host: String) -> Bool {
        host.range(of: #"\Amobile-api[0-9]+\.sms-timing\.com\z"#, options: .regularExpression) != nil
    }

    public static func validHeader(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 512 && value.utf8.allSatisfy { (32...126).contains($0) }
    }
}

public enum ActivityBoxAccountError: LocalizedError {
    case unavailable
    case invalidEmail
    case invalidCode
    case codeRequired
    case signInRequired
    case busy
    case storage

    public var errorDescription: String? {
        switch self {
        case .unavailable: archiveText("Activity Box сейчас недоступен. Попробуйте ещё раз.")
        case .invalidEmail: archiveText("Введите адрес почты, связанный с вашим аккаунтом Activity Box.")
        case .invalidCode: archiveText("Код не подошёл. Сверьте его с письмом или запросите новый.")
        case .codeRequired: archiveText("Сначала запросите код на почту.")
        case .signInRequired: archiveText("Войдите в Activity Box заново.")
        case .busy: archiveText("Дождитесь завершения предыдущего запроса.")
        case .storage: archiveText("Не удалось получить доступ к защищённому хранилищу входа.")
        }
    }
}
