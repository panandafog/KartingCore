import Foundation

public struct ActivityBoxVenue: Decodable, Sendable {
    public let venue: String
    private let server: String
    private let message: String

    #if SWIFT_PACKAGE
    /// The Android device bridge packages the same file as an Android asset.
    public static func bundled(for trackID: String) throws -> Self {
        guard let url = Bundle.module.url(forResource: "ActivityBoxVenues", withExtension: "json"),
              let venue = try JSONDecoder().decode([String: Self].self, from: Data(contentsOf: url))[trackID] else {
            throw ActivityBoxAccountError.unavailable
        }
        return venue
    }
    #endif

    public func connectionCall() throws -> ActivityBoxCall {
        guard ["backend-ru.sms-timing.com", "backend.sms-timing.com"].contains(server),
              ActivityBoxSession.validVenue(venue), !message.isEmpty else { throw ActivityBoxAccountError.unavailable }
        let url = try ActivityBoxCall.endpoint(host: server, path: "api/connectioninfo/encrypted", query: [
            .init(name: "message", value: message), .init(name: "locationType", value: "3"), .init(name: "type", value: "mobile")
        ])
        return ActivityBoxCall(url: url)
    }

    public func connection(from data: Data) throws -> ActivityBoxConnection {
        struct Guest: Decodable {
            let ClientKey: String
            let ServiceAddress: String
            let AccessToken: String
        }
        let guest = try JSONDecoder().decode(Guest.self, from: data)
        guard guest.ClientKey == venue else { throw ActivityBoxAccountError.unavailable }
        return try ActivityBoxConnection(host: guest.ServiceAddress, venue: venue, accessToken: guest.AccessToken)
    }
}

public struct ActivityBoxConnection: Sendable {
    private let host: String
    private let venue: String
    private let accessToken: String

    public init(host: String, venue: String, accessToken: String) throws {
        let token = accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ActivityBoxSession.validHost(host), ActivityBoxSession.validVenue(venue),
              ActivityBoxSession.validHeader(token) else { throw ActivityBoxAccountError.unavailable }
        self.host = host
        self.venue = venue
        self.accessToken = token
    }

    public func catalogueCall() throws -> ActivityBoxCall {
        let url = try ActivityBoxCall.endpoint(host: host, path: "api/features/version/" + venue)
        return ActivityBoxCall(url: url, headers: ["X-Fast-AccessToken": accessToken])
    }

    private static let postRoutes: Set<String> = ["login.basicLogin", "person.setProfile", "person.setPicture"]

    public static let accountRoutes: Set<String> = [
        "device.token", "login.basicLogin", "person.profileV2", "person.profile", "livetiming.settings",
        "person.setProfile", "person.setPicture", "person.hasValidMembershipsV2", "inbox.messages", "dashboard.dataV7",
        "person.picture", "ranking.settingsV2", "ranking.recordsV2",
        "activity-history.list", "activity-history.details", "racestatistics.session", "racestatistics.laps"
    ]

    public func session(catalogue data: Data, additionalRoutes: Set<String> = [],
                        refreshing current: ActivityBoxSession? = nil) throws -> ActivityBoxSession {
        let catalogue = try JSONDecoder().decode(Catalogue.self, from: data)
        let version = catalogue.version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ActivityBoxSession.validHeader(version) else { throw ActivityBoxAccountError.unavailable }
        let allowed = Self.accountRoutes.union(additionalRoutes)
        var routes: [String: ActivityBoxSession.Route] = [:]
        for feature in catalogue.features {
            for action in feature.actions ?? [] {
                guard let name = action.name, let method = action.method, let url = action.url else { continue }
                let key = feature.name + "." + name
                guard allowed.contains(key), url.hasSuffix("/{clientKey}"),
                      !Self.accountRoutes.contains(key) || method == (Self.postRoutes.contains(key) ? "POST" : "GET") else { continue }
                routes[key] = .init(method: method, url: url)
            }
        }
        var result = ActivityBoxSession(host: host, venue: venue, accessToken: accessToken, version: version, routes: routes)
        if let current {
            guard host == current.host, venue == current.venue, accessToken == current.accessToken else {
                throw ActivityBoxAccountError.unavailable
            }
            result = current
            result.version = version
            result.routes = routes
        }
        return result
    }

    private struct Catalogue: Decodable {
        struct Feature: Decodable {
            struct Action: Decodable {
                let name: String?
                let method: String?
                let url: String?
            }
            let name: String
            let actions: [Action]?
        }
        let version: String
        let features: [Feature]
    }
}
