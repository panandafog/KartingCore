import Foundation

/// Applies to reads only. A second failure is returned to the caller.
public enum ReadPolicy {
    public enum Action: String, Sendable {
        case retry, renewSession, alternateFormat, stop
    }

    public static let retryDelaySeconds = 1

    public static func action(status: Int?, authenticated: Bool = false, transientNetworkFailure: Bool = false,
                              retried: Bool = false) -> Action {
        guard !retried else { return .stop }
        switch status {
        case 401 where authenticated: return .renewSession
        case 408, 502, 503, 504: return .retry
        case nil where transientNetworkFailure: return .retry
        case 406, 415: return .alternateFormat
        default: return .stop
        }
    }

    /// The timing site can serve the same protocol as HTML or JSON.
    /// Never change formats in response to throttling or denied access.
    public static func canSwitchFormat(status: Int?, malformed: Bool) -> Bool {
        if let status { return action(status: status) == .alternateFormat }
        return malformed
    }

    public static func rejectsCode(status: Int?, renewing: Bool) -> Bool {
        status == 401 || (!renewing && [400, 403, 404].contains(status ?? 0))
    }
}
