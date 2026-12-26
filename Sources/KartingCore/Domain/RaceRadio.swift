import Foundation

/// One instance per driver, heat and timing feed. The first observation is a silent baseline.
public struct RaceRadio: Codable, Sendable {
    public struct Cue: Encodable, Equatable, Sendable {
        public let finish: Bool
        public let record: Bool
        public let previous: Int?
        public let remaining: Int?
    }

    private var received: TimeInterval?
    private var laps: Int?
    private var passing: TimeInterval?
    private var last: Int?
    private var best: Int?
    private var crossings = 0
    private var finished = false
    private var warnedLaps: Set<Int> = []

    public init() {}

    public mutating func next(driver: LiveDriver, phase: LiveRace.Phase, remaining: Int?, at now: Date,
                              frequency: Int = 1, records: Bool = true, warnings: Bool = true) -> Cue? {
        let stamp = now.timeIntervalSince1970
        if let received, stamp < received { return nil }
        let start = driver.lapStartedAt?.timeIntervalSince1970
        let fresh = received.map { stamp - $0 < 90 } ?? false
        if fresh, phase != .finished {
            // A partial frame must not switch a counted race to timestamp-only detection.
            if let laps {
                guard let count = driver.laps, count >= laps else { return nil }
            } else if passing != nil, driver.laps == nil, start == nil {
                return nil
            }
        }
        defer {
            received = stamp
            laps = driver.laps
            passing = start
            last = driver.lastLap
            best = driver.bestLap
        }
        guard fresh else {
            crossings = 0
            finished = phase == .finished
            warnedLaps = []
            return nil
        }
        guard !finished else { return nil }
        if phase == .finished {
            finished = true
            return Cue(finish: true, record: false, previous: nil, remaining: nil)
        }
        guard phase == .running || phase == .warmup || phase == .snapshot else { return nil }
        let consecutive: Bool
        if let laps, let count = driver.laps {
            guard count > laps else { return nil }
            consecutive = count - laps == 1
        } else {
            guard let passing, let start, start > passing else { return nil }
            consecutive = false
        }
        crossings += 1
        let regular = crossings >= max(1, frequency)
        if regular { crossings = 0 }
        let record = records && driver.lastLap.map { lap in
            lap > 0 && best.map { lap < $0 } == true && (driver.bestLap ?? lap) >= lap
        } == true
        var left: Int?
        if warnings, let remaining, (1...2).contains(remaining), warnedLaps.insert(remaining).inserted {
            left = remaining
        }
        guard regular || record || left != nil else { return nil }
        return Cue(finish: false, record: record, previous: driver.previousLap ?? (consecutive ? last : nil), remaining: left)
    }
}
