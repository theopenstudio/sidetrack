import CryptoKit
import Foundation
import Testing
@testable import Sidetrack

@Suite struct TodoistLink {
    @Test func markdownLinkKeepsWords() {
        #expect(Todoist.plain("Read [the brief](https://example.com/brief) today") == "Read the brief today")
    }

    /// The PKCE challenge for sign-in: RFC 7636's own example.
    @Test func pkceChallenge() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        #expect(Data(SHA256.hash(data: Data(verifier.utf8))).base64URL == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func plainNameUnchanged() { #expect(Todoist.plain("Book dentist ") == "Book dentist") }

    /// State files written before tasks had a link still load.
    @Test func oldTaskLoads() throws {
        let json = #"{"id":"00000000-0000-4000-8000-000000000002","name":"project deck","createdAt":0,"status":"parked","places":[],"wholeApps":[],"carriedOver":false}"#
        let t = try JSONDecoder().decode(FocusTask.self, from: Data(json.utf8))
        #expect(t.link == nil)
    }

    @Test func linkRoundTrips() throws {
        var t = FocusTask(name: "Send Acme invoice")
        t.link = .todoist("8123456789")
        let back = try JSONDecoder().decode(FocusTask.self, from: JSONEncoder().encode(t))
        #expect(back.link == TaskLink(source: "todoist", id: "8123456789"))
    }
}
