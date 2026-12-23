import Foundation
import KartingCore
import Testing

struct RaceRadioTests {
    private let time = Date(timeIntervalSince1970: 1234)

    @Test func frequencyRecordsAndFinishSurviveRoundTrip() throws {
        var radio = RaceRadio()
        var row = LiveDriver(id: "a", laps: 1, lastLap: 32000, bestLap: 32000)
        func next(_ phase: LiveRace.Phase = .running) -> RaceRadio.Cue? {
            radio.next(driver: row, phase: phase, remaining: nil, at: time, frequency: 3)
        }
        #expect(next() == nil)
        row.laps = 2
        #expect(next() == nil)
        radio = try JSONDecoder().decode(RaceRadio.self, from: JSONEncoder().encode(radio))
        row.laps = 3
        row.lastLap = 31999
        row.bestLap = 31999
        #expect(next()?.record == true)
        #expect(next() == nil)
        row.laps = 4
        #expect(next()?.previous == 31999)
        #expect(next(.finished)?.finish == true)
        #expect(next(.finished) == nil)
    }

    @Test func silenceOnPauseReplayAndStaleData() {
        var radio = RaceRadio()
        func next(_ lap: Int, _ phase: LiveRace.Phase, _ seconds: Double) -> RaceRadio.Cue? {
            radio.next(driver: LiveDriver(id: "a", laps: lap, lastLap: 31000), phase: phase, remaining: 2,
                       at: time.addingTimeInterval(seconds))
        }
        #expect(next(1, .running, 0) == nil)
        #expect(next(2, .paused, 1) == nil)
        #expect(next(2, .running, 2) == nil)
        #expect(next(3, .running, 3)?.remaining == 2)
        #expect(next(2, .running, 4) == nil)
        #expect(next(3, .running, 5) == nil)
        let skipped = next(5, .running, 6)
        #expect(skipped != nil && skipped?.previous == nil && skipped?.remaining == nil)
        #expect(next(6, .running, 96) == nil)
        #expect(next(7, .running, 95) == nil)
    }

    @Test func fallbackToPassingAndIgnoreAlreadyFinishedBoard() {
        var radio = RaceRadio()
        var row = LiveDriver(id: "b", lapStartedAt: time)
        #expect(radio.next(driver: row, phase: .running, remaining: nil, at: time) == nil)
        row.lapStartedAt = time.addingTimeInterval(30)
        #expect(radio.next(driver: row, phase: .running, remaining: 1, at: time.addingTimeInterval(30))?.remaining == 1)
        radio = RaceRadio()
        #expect(radio.next(driver: row, phase: .finished, remaining: nil, at: time) == nil)
    }
}
