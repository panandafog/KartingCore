import Foundation

public struct ActivityBoxLiveConfiguration: Sendable, Encodable {
    public let url: URL
    public let subscription: String

    public init(settings data: Data, venue: String) throws {
        let payload = try JSONDecoder().decode(Settings.self, from: data)
        guard payload.settings.host.range(of: #"\Awebserver[0-9]+\.sms-timing\.com\z"#, options: .regularExpression) != nil,
              (1...65535).contains(payload.settings.wssPort),
              let resource = payload.resources.first?.resourceId,
              resource.range(of: #"\A[A-Za-z0-9_ -]{1,50}\z"#, options: .regularExpression) != nil,
              venue.range(of: #"\A[a-z0-9]+\z"#, options: .regularExpression) != nil else {
            throw ArchiveError.format
        }
        var url = URLComponents()
        url.scheme = "wss"
        url.host = payload.settings.host
        url.port = payload.settings.wssPort
        url.path = "/"
        guard let endpoint = url.url else { throw ArchiveError.format }
        self.url = endpoint
        subscription = "START \(resource)@\(venue)"
    }

    private struct Settings: Decodable {
        struct Host: Decodable {
            let host: String
            let wssPort: Int
        }

        struct Resource: Decodable {
            let resourceId: String
        }

        let settings: Host
        let resources: [Resource]
    }
}
