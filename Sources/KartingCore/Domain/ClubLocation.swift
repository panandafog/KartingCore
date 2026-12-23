import Foundation

extension RaceTrack {
    // Venue pins from kartingpitstop.ru/about/contacts/ and kartings.ru/piter/.
    private var point: (longitude: String, latitude: String) {
        switch self {
        case .drive: ("30.367657", "60.033712")
        case .narvskaya: ("30.268187", "59.900399")
        case .premium: ("30.4330871", "59.9300690")
        case .pulkovo: ("30.3202700", "59.8059720")
        case .revo: ("30.239793", "59.991593")
        case .primo: ("30.431146", "59.937422")
        }
    }

    // Regular hours from kartingpitstop.ru/about/contacts/ and primokarting.ru/.
    // Use the signed-in dashboard first for day-specific changes.
    public var regularHours: String { self == .primo ? "11:00–23:00" : "12:00–23:00" }

    public var googleDirections: URL {
        URL(string: "https://www.google.com/maps/dir/")!.appending(queryItems: [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: "\(point.latitude),\(point.longitude)")
        ])
    }

    public var yandexDirections: URL {
        URL(string: "https://yandex.ru/maps/")!.appending(queryItems: [
            URLQueryItem(name: "rtext", value: "~\(point.latitude),\(point.longitude)")
        ])
    }

    public var twoGISDirections: URL {
        URL(string: "https://2gis.ru/routeSearch/to/\(point.longitude),\(point.latitude)")!
    }

    public var clubWebsite: URL {
        let slug: String
        switch self {
        case .drive: slug = "drayv"
        case .narvskaya: slug = "narvskaya"
        case .premium: slug = "pitstop-premium"
        case .pulkovo: slug = "pitstop-pulkovo"
        case .revo: slug = "pitstoprevo"
        case .primo: return URL(string: "https://primokarting.ru/")!
        }
        return URL(string: "https://kartingpitstop.ru/trassy/\(slug)/")!
    }
}
