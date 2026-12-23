import Foundation

/// A validated API call. The platform supplies transport, deadlines and retry policy.
public struct ActivityBoxCall: Sendable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data?

    init(url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil,
         accept: String = "application/json", contentType: String = "application/json") {
        self.url = url
        self.method = method
        var fields = headers
        fields["Accept"] = accept
        if body != nil { fields["Content-Type"] = contentType }
        self.headers = fields
        self.body = body
    }

    static func endpoint(host: String, path: String, query: [URLQueryItem] = []) throws -> URL {
        var target = URLComponents()
        target.scheme = "https"
        target.host = host
        target.path = "/" + path
        if !query.isEmpty {
            target.queryItems = query
            target.percentEncodedQuery = target.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = target.url else { throw ActivityBoxAccountError.unavailable }
        return url
    }
}

extension ActivityBoxSession {
    public func call(_ action: String, method: String, query: [URLQueryItem] = [], body: Data? = nil,
                     accept: String = "application/json") throws -> ActivityBoxCall {
        guard Self.validHost(host), Self.validVenue(venue), Self.validHeader(accessToken), Self.validHeader(version),
              let route = routes[action], route.method == method, route.url.hasSuffix("/{clientKey}") else {
            throw ActivityBoxAccountError.unavailable
        }
        let path = route.url.replacingOccurrences(of: "{clientKey}", with: venue)
        guard path.range(of: #"\Aapi(?:/[A-Za-z0-9_-]+)+\z"#, options: .regularExpression) != nil else {
            throw ActivityBoxAccountError.unavailable
        }
        let url = try ActivityBoxCall.endpoint(host: host, path: path, query: query)
        var headers = ["X-Fast-AccessToken": accessToken, "X-Fast-Version": version]
        if let deviceToken {
            guard Self.validHeader(deviceToken) else { throw ActivityBoxAccountError.unavailable }
            headers["X-Fast-DeviceToken"] = deviceToken
        }
        return ActivityBoxCall(url: url, method: method, headers: headers, body: body, accept: accept,
                               contentType: action == "person.setPicture" ? "application/octet-stream" : "application/json")
    }

    static func validVenue(_ venue: String) -> Bool {
        venue.range(of: #"\A[a-z0-9]{1,64}\z"#, options: .regularExpression) != nil
    }
}
