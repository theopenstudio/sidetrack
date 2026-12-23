import Foundation
import Testing
@testable import Sidetrack

private let deck = FocusTask(name: "Acme pitch deck")
private let invoice = FocusTask(name: "Invoice for Acme")
private let slack = Place(bundleID: "com.tinyspeck.slackmacgap", appName: "Slack", title: "general")

private func checkIn(current: FocusTask? = deck, jumped: [FocusTask] = [invoice]) -> CheckIn {
    var c = CheckIn(place: slack, current: current, resume: nil, suggestion: "", read: nil)
    c.jumpedFrom = jumped
    return c
}

private func said(_ words: String, _ c: CheckIn = checkIn()) -> CheckInAction? { VoiceIntent.parse(words, c)?.0 }

@Suite struct SpokenPhrases {
    @Test func same() { #expect(said("still on it") == .same(wholeApp: false)) }
    @Test func sameApp() { #expect(said("this whole app is part of it") == .same(wholeApp: true)) }
    @Test func doneWithNext() { #expect(said("done") == .finishAndReturn(invoice.id)) }
    @Test func doneWithNothingWaiting() { #expect(said("done", checkIn(jumped: [])) == .finish) }
    @Test func resume() { #expect(said("back to the invoice") == .resume(invoice.id, bringForward: true)) }
    @Test func doneAndBack() { #expect(said("done, back to the invoice") == .finishAndReturn(invoice.id)) }
    @Test func bareTaskName() { #expect(said("invoice") == .resume(invoice.id, bringForward: true)) }
    @Test func new() { #expect(said("I moved on to the budget") == .start("Budget")) }
    @Test func doneAndNew() { #expect(said("finished, moving on to the budget") == .finishAndStart("Budget")) }
    @Test func glance() { #expect(said("just a glance") == .glance) }
    @Test func ignoreForNow() { #expect(said("skip this app for now") == .ignoreForNow) }
    @Test func ignoreApp() { #expect(said("ignore this app") == .ignoreApp) }
    @Test func ignoreByName() { #expect(said("never ask about slack") == .ignoreApp) }

    @Test func distractedFor() throws {
        guard case .distracted(let since)? = said("I got distracted for the last 20 minutes") else {
            Issue.record("not distracted"); return
        }
        let ago = Date().timeIntervalSince(try #require(since))
        #expect(abs(ago - 20 * 60) < 5)
    }

    private func sleptFor(_ words: String) -> TimeInterval? {
        guard case .sleep(let until)? = said(words) else { return nil }
        return until.timeIntervalSinceNow
    }
    @Test func sleepDefault() { #expect(sleptFor("go to sleep") != nil) }
    @Test func sleepAnHour() { #expect(abs((sleptFor("leave me alone for an hour") ?? 0) - 3600) < 5) }
    @Test func sleepTwoHours() { #expect(abs((sleptFor("sleep for two hours") ?? 0) - 7200) < 5) }
    @Test func sleepToday() {
        let until = Date().addingTimeInterval(sleptFor("snooze for the rest of the day") ?? 0)
        #expect(abs(until.timeIntervalSince(SleepLength.today.end())) < 1)
    }
    @Test func wakeUp() {
        var c = checkIn()
        c.asleep = true
        #expect(said("now I'm going to wake up", c) == .wake)
    }
    @Test func wakeWhileAwakeIsNotATask() { #expect(said("wake up") == .wake) }
    @Test func sleepIsNotOfferedWhileAsleep() {
        var c = checkIn()
        c.asleep = true
        #expect(said("go to sleep", c) == nil)
    }
    @Test func backToATaskIsNotWake() { #expect(said("back to the invoice") == .resume(invoice.id, bringForward: true)) }
    @Test func sleepStudyIsATask() { #expect(said("switching to the sleep study") == .start("Sleep study")) }

    @Test func noCurrentTaskMeansNoSame() { #expect(said("still on it", checkIn(current: nil)) == nil) }
}

@Suite struct AIAnswers {
    private func answer(_ read: VoiceRead, _ c: CheckIn = checkIn()) -> CheckInAction? {
        VoiceIntent.answer(read, heard: "", c)?.0
    }

    @Test func resumeByID() {
        #expect(answer(VoiceRead(action: "resume", task_id: invoice.id.uuidString)) == .resume(invoice.id, bringForward: true))
    }
    @Test func resumeUnknownID() { #expect(answer(VoiceRead(action: "resume", task_id: UUID().uuidString)) == nil) }
    @Test func doneWithNothingWaiting() { #expect(answer(VoiceRead(action: "done"), checkIn(jumped: [])) == .finish) }
    @Test func newWithName() {
        #expect(answer(VoiceRead(action: "new", task_name: "email Dana", finished: true)) == .finishAndStart("Email Dana"))
    }
    @Test func distractedMinutes() {
        guard case .distracted(let since)? = answer(VoiceRead(action: "distracted", minutes: 30)) else {
            Issue.record("not distracted"); return
        }
        #expect(since != nil)
    }
    @Test func removedBreak() { #expect(answer(VoiceRead(action: "break")) == nil) }
    @Test func unavailable() { #expect(answer(VoiceRead(action: "same"), checkIn(current: nil)) == nil) }
    @Test func unclear() { #expect(answer(VoiceRead(action: "unclear")) == nil) }
}

@Suite struct Registry {
    @Test func idsAreUnique() { #expect(Set(VoiceCommand.all.map(\.id)).count == VoiceCommand.all.count) }

    @Test func everyCommandCanBeSaid() {
        for command in VoiceCommand.all where command.id != "unclear" {
            #expect(!command.phrases.isEmpty, "\(command.id) has no phrases")
            #expect(!command.example.isEmpty, "\(command.id) has no example")
        }
    }

    @Test func examplesParseToTheirCommand() {
        // The examples go back to "the deck" and move on to "the invoice".
        let c = checkIn(current: FocusTask(name: "Quarterly budget"), jumped: [deck])
        for command in VoiceCommand.all where !command.example.isEmpty {
            let expected = command.make(c, VoiceArgs(task: deck, name: "the invoice"))?.0
            #expect(said(command.example, c).map(kind) == expected.map(kind), "\"\(command.example)\"")
        }
    }

    @Test func choicesFollowTheCheckIn() {
        let ids = VoiceCommand.choices(for: checkIn(current: nil, jumped: [])).map(\.id)
        #expect(!ids.contains("same") && !ids.contains("done") && !ids.contains("resume") && !ids.contains("ignore_for_now"))
        #expect(ids.contains("new") && ids.contains("unclear"))
    }
}

/// Which case, without its values.
private func kind(_ a: CheckInAction) -> String { String(describing: a).prefix { $0 != "(" }.description }

/// "Sidetracked" means moving on to other real work now, not Distracted.
@Suite struct SidetrackedIsNotDistracted {
    @Test func notDistracted() {
        let c = CheckIn(place: Place(bundleID: "x", appName: "Slack", title: ""), current: FocusTask(name: "Deck"),
                        resume: nil, suggestion: "", read: nil)
        if case .distracted? = VoiceIntent.parse("I got sidetracked for the last 20 minutes", c)?.0 { Issue.record("read as Distracted") }
    }
}
