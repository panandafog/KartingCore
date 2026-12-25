import Foundation
import KartingCore
import Testing

struct AuthorizationTests {
    private let catalogue = Data("""
    {"version":"v1","features":[
      {"name":"device","actions":[{"name":"token","method":"GET","url":"api/device/{clientKey}"}]},
      {"name":"login","actions":[{"name":"basicLogin","method":"POST","url":"api/signin/{clientKey}"}]},
      {"name":"person","actions":[{"name":"profile","method":"GET","url":"api/profile/{clientKey}"},
        {"name":"profileV2","method":"POST","url":"api/profile/{clientKey}"},
        {"name":"unused","method":"GET","url":"api/test/{clientKey}"}]}
    ]}
    """.utf8)
    private let device = Data(#""fixture""#.utf8)
    private let success = Data(#"{"loggedIn":true,"tag":"test0001"}"#.utf8)

    private func connection(_ venue: String = "test") throws -> ActivityBoxConnection {
        try ActivityBoxConnection(host: "mobile-api1.sms-timing.com", venue: venue, accessToken: "fixture")
    }

    @Test func bundledVenueConfiguration() throws {
        for id in ["premium", "narvskaya", "pulkovo", "revo"] {
            let venue = try ActivityBoxVenue.bundled(for: id)
            #expect(try venue.connectionCall().url.scheme == "https")
        }
        #expect(throws: ActivityBoxAccountError.unavailable) {
            try ActivityBoxVenue.bundled(for: "unknown")
        }
    }

    @Test func validateDiscoveryAndDevice() throws {
        let data = Data(#"{"venue":"test","server":"backend.sms-timing.com","message":"a+b"}"#.utf8)
        let venue = try JSONDecoder().decode(ActivityBoxVenue.self, from: data)
        #expect(try venue.connectionCall().url.query?.contains("message=a%2Bb") == true)
        let wrong = Data(#"{"ClientKey":"other","ServiceAddress":"mobile-api1.sms-timing.com","AccessToken":"fixture"}"#.utf8)
        #expect(throws: ActivityBoxAccountError.unavailable) { try venue.connection(from: wrong) }
        #expect(throws: ActivityBoxAccountError.unavailable) {
            try ActivityBoxConnection(host: "mobile-api1.sms-timing.com.example.org", venue: "test", accessToken: "fixture")
        }
        let session = try connection().session(catalogue: catalogue)
        #expect(session.profileAction == "person.profile")
        #expect(session.routes["person.unused"] == nil)
        #expect(try session.deviceCall(.tablet, platform: .apple).url.query?.contains("os=1&kind=2") == true)
        #expect(try session.deviceCall(.phone, platform: .android).url.query?.contains("os=2&kind=1") == true)
        #expect(throws: ActivityBoxAccountError.signInRequired) { try session.loginCall(.code("test1234")) }
        #expect(throws: ActivityBoxAccountError.unavailable) {
            try session.registering(device: .phone, response: Data(#""bad\nheader""#.utf8))
        }
    }

    @Test func emailAndQRKeepSeparateCredentials() throws {
        let session = try connection().session(catalogue: catalogue).registering(device: .phone, response: device)
        let request = try session.loginCall(.email(" Test@Example.org "))
        #expect(request.url.query == "locale=ru")
        #expect(request.method == "POST")
        #expect(try JSONDecoder().decode([String: String].self, from: request.body ?? Data())["userInput"] == "test@example.org")
        let code = try session.loginCall(.code(" SAMPLE11 "))
        #expect(code.url.query == "defaultTemplate=true")
        let rejected = Data(#"{"loggedIn":false}"#.utf8)
        try ActivityBoxSession.verifyCodeRequest(rejected)
        #expect(throws: ActivityBoxAccountError.invalidCode) { try session.authorized(response: rejected, code: "sample11", email: nil) }
        let email = try session.authorized(response: success, code: "sample11", email: "test@example.org")
        #expect(email.scannedCode == nil && email.signInAddress?.verifiedAt != nil)
        let login = try session.authorized(response: success, code: "sample11", email: nil)
        let license = try #require(login.raceLicenseQR)
        #expect(LicenseScan(license)?.code == "test0001")
        #expect(login.signInAddress == nil && login.scannedCode == "sample11")
        let transfer = try #require(LicenseScan.transferPayload(license: license, code: "sample11"))
        #expect(LicenseScan(transfer)?.code == "sample11")
        let saved = try JSONDecoder().decode(ActivityBoxSession.self, from: JSONEncoder().encode(login))
        let refreshed = try connection().session(catalogue: catalogue, refreshing: saved)
        #expect(refreshed == login)
        #expect(throws: ActivityBoxAccountError.unavailable) { try connection("other").session(catalogue: catalogue, refreshing: login) }
        let renewed = try session.authorized(response: success, code: "sample11", email: nil, renewing: login)
        #expect(renewed.matchesAuthorization(login) && !renewed.matchesTokens(login))
    }

    @Test func licenseUsesServerTagAcrossTheEmailChallenge() throws {
        let session = try connection().session(catalogue: catalogue).registering(device: .phone, response: device)
        func fallback(_ call: ActivityBoxCall) throws -> String {
            let input = try JSONDecoder().decode([String: String].self, from: call.body ?? Data())
            return try #require(input["fallbackTag"])
        }
        let proposed = try fallback(session.loginCall(.email("pilot@example.org")))
        #expect(UUID(uuidString: proposed)?.uuidString.lowercased() == proposed)
        let resumed = try JSONDecoder().decode(ActivityBoxSession.self, from: JSONEncoder().encode(session))
        #expect(try fallback(resumed.loginCall(.code("sample11"))) == proposed)
        let tag = "00000000-0000-4000-8000-000000000abc"
        let reply = Data(#"{"loggedIn":true,"tag":"\#(tag)","loginCode":"sample11"}"#.utf8)
        let account = try resumed.authorized(response: reply, code: "sample11", email: "pilot@example.org")
        #expect(account.raceLicenseQR == #"https://smstim.in?["test","\#(tag)"]"#)
        #expect(account.scannedCode == nil)
        let next = try connection().session(catalogue: catalogue).registering(device: .tablet, response: device)
        #expect(try fallback(next.loginCall(.code("sample11"))) != proposed)
    }

    @Test func legacySessionNeedsServerConfirmationNotTheLoginCode() throws {
        let session = try connection().session(catalogue: catalogue).registering(device: .phone, response: device)
        for reply in [#"{"loggedIn":true}"#, #"{"loggedIn":true,"tag":"sample11","loginCode":"sample11"}"#] {
            let account = try session.authorized(response: Data(reply.utf8), code: "sample11", email: nil)
            #expect(account.raceLicenseQR == nil)
        }
        let legacy = Data("""
        {"host":"mobile-api1.sms-timing.com","venue":"test","accessToken":"fixture","routes":{},"version":"v1",
         "deviceToken":"fixture","scannedCode":"sample11","raceLicenseTag":"sample11"}
        """.utf8)
        var account = try JSONDecoder().decode(ActivityBoxSession.self, from: legacy)
        #expect(account.raceLicenseQR == nil)
        #expect(account.raceLicenseQuery.first?.name == "fallbackTag")
        #expect(UUID(uuidString: account.raceLicenseQuery.first?.value ?? "") != nil)
        func status(_ text: String) throws -> ActivityBoxSession.RaceLicenseStatus {
            try JSONDecoder().decode(ActivityBoxSession.RaceLicenseStatus.self, from: Data(text.utf8))
        }
        #expect(try !account.recoverRaceLicense(from: status(#"{"hasPerson":false,"tag":"fixture1"}"#)))
        #expect(try !account.recoverRaceLicense(from: status(#"{"hasPerson":true,"tag":"sample11"}"#)))
        #expect(account.raceLicenseQR == nil)
        let tag = "00000000-0000-4000-8000-000000000abc"
        #expect(try account.recoverRaceLicense(from: status(#"{"hasPerson":true,"tag":"\#(tag)"}"#)))
        let saved = try JSONDecoder().decode(ActivityBoxSession.self, from: JSONEncoder().encode(account))
        #expect(saved.raceLicenseQR == #"https://smstim.in?["test","\#(tag)"]"#)
        #expect(saved.scannedCode == "sample11")
        #expect(try !account.recoverRaceLicense(from: status(#"{"hasPerson":true,"tag":"fixture2"}"#)))
    }

    @Test func profileHandlesLongIdentifiers() throws {
        let data = Data(#"{"personId":63000000000000001,"firstName":"Lee","name":"Lee Test","alias":"Lee Test"}"#.utf8)
        let profile = try JSONDecoder().decode(ActivityBoxProfile.self, from: data)
        #expect(profile.personId == "63000000000000001")
        #expect(profile.displayName == "Lee Test" && profile.displayAlias == nil)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ActivityBoxProfile.self, from: Data(#"{"personId":0}"#.utf8))
        }
    }
}
