import Foundation
import KartingCore
import Testing

struct ActivityBoxProfileUpdateTests {
    @Test func profileEditsRequireACurrentOwnerAndValidPayload() throws {
        let data = Data(#"{"personId":63000000000000001,"allowEdit":true,"alias":" Jet "}"#.utf8)
        let profile = try JSONDecoder().decode(ActivityBoxProfile.self, from: data)
        #expect(profile.permitsEditing(owner: "63000000000000001"))
        #expect(!profile.permitsEditing(owner: "63000000000000002"))
        var session = ActivityBoxSession(host: "mobile-api1.sms-timing.com", venue: "premium",
                                         accessToken: "fixture", version: "1", routes: [
            "person.setProfile": .init(method: "POST", url: "api/person/setProfile/{clientKey}"),
            "person.setPicture": .init(method: "POST", url: "api/person/setPicture/{clientKey}")
        ])
        let fields = ActivityBoxProfileFields(profile)
        #expect(throws: ActivityBoxAccountError.self) { try session.profileCall(.fields(fields)) }
        session.deviceToken = "fixture"
        let request = try session.profileCall(.fields(fields))
        let sent = try JSONDecoder().decode([String: String].self, from: #require(request.body))
        #expect(sent == ["alias": "Jet", "firstName": "", "name": ""])
        #expect(request.headers["Content-Type"] == "application/json")
        #expect(throws: ActivityBoxAccountError.self) { try session.profileCall(.photo(Data())) }
        let jpeg = Data([255, 216, 255, 217])
        let photo = try session.profileCall(.photo(jpeg))
        #expect(photo.headers["Content-Type"] == "application/octet-stream")
        #expect(photo.body == jpeg)
        #expect(throws: ActivityBoxAccountError.self) { try ActivityBoxSession.validateProfileUpdate(Data("false".utf8)) }
        try ActivityBoxSession.validateProfileUpdate(Data())
    }
}
