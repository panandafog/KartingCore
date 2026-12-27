import Foundation

extension LiveRace {
    var stableID: String? {
        guard let id, !id.isEmpty, id != "0", id != "0:" + name else { return nil }
        return id
    }

    /// Scope this key to one club and feed. Keep using `id` for provider requests.
    public var sessionKey: String {
        if let stableID { return stableID }
        let start = localStart ?? startedAt ?? startReceivedAt
        return "local:" + name + ":" + (start.map { String($0.timeIntervalSince1970) } ?? "unknown")
    }

    /// Call once for each complete snapshot, after rejecting out-of-order frames.
    /// A grid moving to running is the same heat, including a late published start time.
    public mutating func identifySession(after previous: LiveRace?, at received: Date) {
        guard stableID == nil else { localStart = nil; return }
        localStart = startedAt ?? startReceivedAt ?? received
        guard let previous, previous.stableID == nil, previous.name == name else { return }
        if let start = startedAt, let old = previous.startedAt, start != old { return }
        let restarted = previous.flag == .finished && flag != .finished && flag != .stopped
        let reset = flag != .finished && flag != .stopped && countersRestarted(after: previous)
        if restarted || reset {
            localStart = received
        } else {
            localStart = previous.localStart ?? previous.startedAt ?? previous.startReceivedAt ?? localStart
        }
    }

    private func countersRestarted(after previous: LiveRace) -> Bool {
        // A partial grid with just a backmarker cannot prove a reset.
        guard !drivers.isEmpty, drivers.allSatisfy({ (0...1).contains($0.laps ?? -1) }) else { return false }
        let advanced = previous.drivers.filter { ($0.laps ?? 0) >= 2 }
        guard !advanced.isEmpty else { return false }
        let ids = Set(drivers.map(\.id))
        return advanced.contains { ids.contains($0.id) } || drivers.count >= previous.drivers.count
    }

    /// A transport heartbeat is not a standings update. Both clocks must be fresh.
    public func hasFreshStandings(receivedAt: Date?, at now: Date) -> Bool {
        guard let receivedAt, (-5..<90).contains(now.timeIntervalSince(receivedAt)) else { return false }
        return !timingIsStale(at: now)
    }

    /// Positive milliseconds to directly adjacent positions in the same race.
    /// Never treat a qualifying delta, lap count or sector count as a time gap.
    public func intervals(for row: LiveDriver) -> (ahead: Int?, behind: Int?) {
        guard ranking != .bestLap, let position = row.position, position > 0, position <= drivers.count,
              drivers.lazy.filter({ $0.id == row.id }).prefix(2).count == 1 else { return (nil, nil) }
        let positions = Dictionary(grouping: drivers, by: \.position)
        guard positions[position]?.count == 1, positions[position]?.first?.id == row.id else { return (nil, nil) }
        func interval(to place: Int) -> Int? {
            guard place > 1, let back = positions[place], back.count == 1,
                  let front = positions[place - 1], front.count == 1, back[0].id != front[0].id else { return nil }
            if let laps = back[0].laps, let other = front[0].laps, laps != other || laps <= 0 { return nil }
            if let gap = back[0].interval {
                guard case .milliseconds(let ms) = gap, ms > 0 else { return nil }
                return ms
            }
            guard let laps = back[0].laps, laps == front[0].laps, laps > 0,
                  let leader = positions[1], leader.count == 1, leader[0].laps == laps,
                  case .milliseconds(let behind) = back[0].leaderGap, behind > 0 else { return nil }
            if place == 2 { return behind }
            guard case .milliseconds(let ahead) = front[0].leaderGap, ahead >= 0, behind > ahead else { return nil }
            return behind - ahead
        }
        return (interval(to: position), interval(to: position + 1))
    }
}
