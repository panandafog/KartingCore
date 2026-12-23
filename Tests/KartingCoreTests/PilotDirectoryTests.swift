import Foundation
import KartingCore
import Testing

struct PilotDirectoryTests {
    private func pilot(_ id: Int, on track: RaceTrack = .premium) -> Pilot {
        Pilot(reference: TimingProfileReference(track: track, kind: .driver, id: id)!, name: "Sam", nickname: "Rocket")
    }

    private func link(_ driver: Int, _ member: String) -> PilotLink {
        PilotLink(archive: pilot(driver), activityBox: .init(track: .premium, id: member, name: "Box"))
    }

    @Test func conflictsAndClubIsolation() {
        let pair = link(1, "123")
        let foreign = PilotLink(archive: pilot(1, on: .revo), activityBox: pair.activityBox)
        #expect(PilotLink.confirmed([pair, pair, foreign], on: .premium) == [pair])
        #expect(PilotLink.confirmed([pair, link(2, "123")], on: .premium).isEmpty)
        #expect(PilotLink.confirmed([pair, link(1, "456")], on: .premium).isEmpty)
        #expect(PilotLink.confirmed([pair], on: .premium, excluding: [link(2, "123")]).isEmpty)
        let rows = PilotIdentity.unified(on: .premium, archive: [pilot(1), pilot(2), pilot(1, on: .revo)],
                                         members: [pair.activityBox], links: [pair])
        #expect(rows.count == 2)
        #expect(rows.filter { $0.matches(" 123 ") }.map(\.archive) == [pilot(1)])
        #expect(rows.filter { $0.matches("rocket") }.count == 2)
    }

    @Test func manualChoiceDoesNotOverrideAccount() {
        func own(_ signedIn: Bool, _ id: String?) -> Pilot? {
            PilotIdentity.ownArchive(on: .premium, signedIn: signedIn, personID: id, selected: pilot(2), links: [link(1, "123")])
        }
        #expect(own(false, nil) == pilot(2))
        #expect(own(true, "123") == pilot(1))
        #expect(own(true, nil) == nil)
        #expect(own(true, "456") == nil)
    }

    @Test func archiveIndexRoundTrip() throws {
        var index = ArchivePilotIndex()
        index.seed([pilot(2), pilot(1), pilot(1)])
        let restored = try JSONDecoder().decode(ArchivePilotIndex.self, from: JSONEncoder().encode(index))
        #expect(restored.matches("Sam").map(\.id.id) == [1, 2])
        #expect(restored.matches("").isEmpty)
        #expect(restored.matches("", includeAll: true).count == 2)
    }

    @Test func evidenceMayArriveInEitherOrder() throws {
        let start = Date(timeIntervalSince1970: 3600)
        let row = try #require(PilotResultIndex.Result(name: "Sam", date: start, kart: "5", lap: 31234, reference: pilot(1).reference))
        let data = Data(#"[{"position":1,"personId":63000000000000001,"participant":"SAM","kart":"5","score":"31.234","date":"1970-01-01T00:00:00Z"}]"#.utf8)
        let records = try JSONDecoder().decode([ActivityBoxPilotRanking].self, from: data)
        var index = PilotResultIndex()
        let first = index.add([], records: records, on: .premium)
        let foreign = index.add([row], records: records, on: .revo)
        let second = index.add([row], records: [], on: .premium)
        #expect(first && !foreign && second)
        #expect(index.candidates(on: .premium).first?.activityBox.id == "63000000000000001")
        #expect(index.candidates(on: .revo).isEmpty)
    }

    @Test func widerWindowRequiresLapsAndMatchingTitleAtLongDistances() throws {
        let date = try #require(ArchiveTime.date("10.03.2026 10:00", format: "dd.MM.yyyy HH:mm"))
        func heat(_ id: Int, _ time: String, _ title: String = "Heat") -> HeatSummary {
            HeatSummary(id: id, name: title, date: "10.03.2026", time: time, driverCount: nil)
        }
        let heats = [heat(1, "10:00"), heat(2, "09:00"), heat(3, "09:00", "Other")]
        let narrow = PilotHeatSearch(track: .premium, start: date, name: "Heat")
        let wide = PilotHeatSearch(track: .premium, start: date, name: "Heat", hasLapSequence: true)
        #expect(narrow.candidates(in: heats).map(\.heat.id) == [1])
        #expect(wide.candidates(in: heats).map(\.heat.id) == [1, 2])
        #expect(wide.candidates(in: (1...5).map { heat($0, "10:00") }).isEmpty)
    }
}
