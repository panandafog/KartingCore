import Foundation

public struct LapTrendPoint: Identifiable {
    public let id: String
    public let title: String
    public let date: Date
    public let milliseconds: Int

    public init(id: String, title: String, date: Date, milliseconds: Int) {
        self.id = id
        self.title = title
        self.date = date
        self.milliseconds = milliseconds
    }
}

public struct LapTrend {
    public let points: [LapTrendPoint]

    public init(points: [LapTrendPoint]) {
        self.points = points.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    public var runningAverages: [LapTrendPoint] {
        var total = 0.0
        return points.enumerated().compactMap { index, point in
            total += Double(point.milliseconds)
            guard index > 0 else { return nil }
            let mean = (total / Double(index + 1)).rounded()
            guard let milliseconds = Int(exactly: mean) else { return nil }
            return LapTrendPoint(id: point.id, title: point.title, date: point.date, milliseconds: milliseconds)
        }
    }
}

public enum ProgressPeriod: CaseIterable {
    case day, week, month, year, all

    public func intervals(for dates: [Date]) -> [DateInterval] {
        let component: Calendar.Component
        switch self {
        case .day: component = .day
        case .week: component = .weekOfYear
        case .month: component = .month
        case .year: component = .year
        case .all: return []
        }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = ArchiveTime.moscow
        return Set(dates.compactMap { calendar.dateInterval(of: component, for: $0) }).sorted { $0.start < $1.start }
    }
}

public struct ProgressFilter {
    public var period: ProgressPeriod = .all
    public var start: Date?

    public init(period: ProgressPeriod = .all, start: Date? = nil) {
        self.period = period
        self.start = start
    }

    public func interval(in intervals: [DateInterval]) -> DateInterval? {
        intervals.first { $0.start == start } ?? intervals.last
    }

    public func includes(_ date: Date?, in interval: DateInterval?) -> Bool {
        guard period != .all else { return true }
        guard let date, let interval else { return false }
        return date >= interval.start && date < interval.end
    }
}
