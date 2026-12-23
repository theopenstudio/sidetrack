import Testing
@testable import Sidetrack

@Suite struct BackToTask {
    private let doc = Place(bundleID: "com.apple.Pages", appName: "Pages", title: "Invoice.pages")
    private let chat = Place(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", title: "general")

    private func task(_ name: String, places: [Place] = [], wholeApps: [String] = []) -> FocusTask {
        FocusTask(name: name, status: .parked, places: places, wholeApps: wholeApps)
    }

    @Test func exactWindowSwitches() {
        let invoice = task("Invoice", places: [doc])
        #expect(FocusTask.backTo(doc, among: [invoice])?.id == invoice.id)
    }

    @Test func wholeAppOnlyAsks() {
        #expect(FocusTask.backTo(chat, among: [task("Reply to Dana", wholeApps: [chat.bundleID])]) == nil)
    }

    @Test func twoOwnersAsk() {
        let a = task("Invoice", places: [doc]), b = task("Taxes", places: [doc])
        #expect(FocusTask.backTo(doc, among: [a, b]) == nil)
    }

    @Test func anotherTaskOwningTheAppAsks() {
        let a = task("Invoice", places: [doc]), b = task("Pages work", wholeApps: [doc.bundleID])
        #expect(FocusTask.backTo(doc, among: [a, b]) == nil)
    }

    @Test func untitledWindowAsks() {
        let blank = Place(bundleID: doc.bundleID, appName: "Pages", title: "")
        #expect(FocusTask.backTo(blank, among: [task("Invoice", places: [blank])]) == nil)
    }

    @Test func appNamedWindowAsks() {
        let claude = Place(bundleID: "com.anthropic.claudefordesktop", appName: "Claude", title: "Claude")
        #expect(FocusTask.backTo(claude, among: [task("Website fixes", places: [claude])]) == nil)
    }

    @Test func appNamedWindowWithDirectionMarksAsks() {
        let whatsApp = Place(bundleID: "net.whatsapp.WhatsApp", appName: "\u{200E}WhatsApp", title: "\u{200E}WhatsApp ")
        #expect(FocusTask.backTo(whatsApp, among: [task("Reply", places: [whatsApp])]) == nil)
    }

    @Test func titleContainingAppNameSwitches() {
        let call = Place(bundleID: "net.whatsapp.WhatsApp", appName: "\u{200E}WhatsApp", title: "\u{200E}Dean Shalem - WhatsApp video call")
        let t = task("Call", places: [call])
        #expect(FocusTask.backTo(call, among: [t])?.id == t.id)
    }

    @Test func doneTaskIgnored() {
        var invoice = task("Invoice", places: [doc])
        invoice.status = .done
        #expect(FocusTask.backTo(doc, among: [invoice]) == nil)
    }

    @Test func otherWindowNoMatch() {
        let other = Place(bundleID: doc.bundleID, appName: "Pages", title: "Letter.pages")
        #expect(FocusTask.backTo(other, among: [task("Invoice", places: [doc])]) == nil)
    }
}
