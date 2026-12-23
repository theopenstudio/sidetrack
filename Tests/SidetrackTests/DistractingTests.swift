import Foundation
import Testing
@testable import Sidetrack

private func place(_ app: String, _ title: String = "") -> Place { Place(bundleID: "test", appName: app, title: title) }

@Suite struct DistractingList {
    @Test func titleMatches() { #expect(Distracting.match(place("Safari", "Home / X"), in: Distracting.defaults) == "X") }
    @Test func anyCase() { #expect(Distracting.match(place("Google Chrome", "cats - youtube"), in: Distracting.defaults) == "YouTube") }
    @Test func appNameMatches() { #expect(Distracting.match(place("Reddit"), in: Distracting.defaults) == "Reddit") }
    @Test func wholeWordsOnly() { #expect(Distracting.match(place("Xcode", "Sidetrack: Store.swift"), in: Distracting.defaults) == nil) }
    @Test func workIsNotDistracting() { #expect(Distracting.match(place("Slack", "general"), in: Distracting.defaults) == nil) }
    @Test func siteMatches() {
        var p = place("Google Chrome", "Home")
        p.page = "https://x.com/home"
        #expect(Distracting.match(p, in: Distracting.defaults) == "X")
    }
    @Test func emptyListMatchesNothing() { #expect(Distracting.match(place("Safari", "Home / X"), in: []) == nil) }

    @Test func parseDropsBlanksAndRepeats() {
        #expect(Distracting.parse("Reddit\n\n  reddit \nTikTok\n") == ["Reddit", "TikTok"])
    }
}
