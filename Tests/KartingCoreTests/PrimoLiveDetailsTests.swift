import KartingCore
import Testing

struct PrimoLiveDetailsTests {
    @Test func commandsAndResponseValidation() throws {
        let row = try #require(PrimoLiveDriverReference(raceID: "heat", driverID: "r14"))
        let request = try PrimoLiveDetailsRequest(reference: row, lapLimit: 60)
        #expect(request.laps == "D#-60#D14.L")
        #expect(request.info == "D#-999#D14.P#1#D14.INF")
        #expect(request.port == "8300")
        #expect(throws: ArchiveError.self) { try PrimoLiveDetailsRequest(reference: row, lapLimit: 0) }
        #expect(try PrimoLiveDetailsRequest.response(" error\n") == "")
        #expect(throws: ArchiveError.self) { try PrimoLiveDetailsRequest.response(" <html>") }
    }

    @Test func timeCorrectionsAndPartialSectors() throws {
        let row = try #require(PrimoLiveDriverReference(raceID: "heat", driverID: "r14"))
        let laps = """
        D140.L1#0|0|0|31000
        D14.L4#0||0|0
        D14.L3#0|0|0|30200
        D14.L2#0|0|0|30100
        D14.L3#9200G||9600|30000P
        """
        let data = PrimoLiveDriverDetails.parse(laps: laps, info: nil, reference: row)
        #expect(data.laps.map(\.number) == [2, 3])
        #expect(data.laps.last?.time == 30000)
        #expect(data.laps.last?.sectors == [9200, nil, 9600])
        #expect(!data.infoAvailable)
    }

    @Test func onlyOneMemberFromTheSameClubAndRow() throws {
        let row = try #require(PrimoLiveDriverReference(raceID: "heat", driverID: "14"))
        let info = """
        D140.INF#<info id="14" center="51" member="777"/>
        D14.INF#<info id="14" center="52" member="555"/>
        D14.INF#<info id="15" center="51" member="333"/>
        D14.P1#1|3|0|0|11000
        D14.INF#<info id="r14" center="51" member="987654321012345678"><driver member="999"/></info>
        """
        let data = PrimoLiveDriverDetails.parse(laps: "", info: info, reference: row)
        #expect(data.memberID == "987654321012345678")
        #expect(data.pits.first?.lap == 3)
        #expect(data.pits.first?.duration == 11000)
        let conflict = info + "\nD14.INF#<info id='14' center='51' member='777'/>"
        #expect(PrimoLiveDriverDetails.parse(laps: "", info: conflict, reference: row).memberID == nil)
    }
}
