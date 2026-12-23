import Foundation

/// Everything a spoken answer carries besides which command it is.
struct VoiceArgs {
    /// A jumped-from task they named.
    var task: FocusTask?
    /// A new task's name, in their words.
    var name: String?
    /// They also said the current task is done.
    var finished = false
    /// How far back, for Distracted.
    var minutes: Double?
}

/// One thing you can say to a check-in. This list is the only place voice answers are defined:
/// the phrase matcher (`VoiceIntent.parse`), the AI's choices (`AIClient.interpret`) and the Help page all read it.
/// A new spoken answer is a new entry here.
struct VoiceCommand {
    /// Also the value the AI answers with.
    let id: String
    /// What it means, as the AI is told it.
    let meaning: String
    /// How you'd say it, for the Help page. Empty: not listed.
    let example: String
    /// Words that pick it on this Mac, without the AI.
    let phrases: [String]
    /// Whether it makes sense for this check-in. The AI is only offered these.
    let available: (CheckIn) -> Bool
    /// The answer and the line shown while it waits to lock in, or nil when the args don't fit.
    let make: (CheckIn, VoiceArgs) -> (CheckInAction, String)?

    /// In the order the AI and the Help page list them.
    static let all: [VoiceCommand] = [same, sameApp, done, resume, new, distracted, glance, ignoreForNow, ignoreApp,
                                      sleep, wake, unclear]

    static func named(_ id: String) -> VoiceCommand? { all.first { $0.id == id } }

    /// What can be said to this check-in.
    static func choices(for c: CheckIn) -> [VoiceCommand] { all.filter { $0.available(c) } }

    /// "Things you can say", for the Help page.
    static var helpText: String {
        let said = all.map(\.example).filter { !$0.isEmpty }.map { "\"\($0)\"" }.joined(separator: ", ")
        return said + ". Anything else short becomes a new task's name; the AI reads longer answers when it's on."
    }
}

extension VoiceCommand {
    static let same = VoiceCommand(
        id: "same",
        meaning: "Still on the current task; this window is part of it (\"still on it\", \"this is for the same thing\").",
        example: "Still on it",
        phrases: ["still", "same", "yes", "yeah", "yep", "yup", "correct", "continuing", "keep going", "part of",
                  "related", "on it"],
        available: { $0.current != nil },
        make: { c, _ in c.current.map { (.same(wholeApp: false), "Still on \($0.name)") } })

    static let sameApp = VoiceCommand(
        id: "same_app",
        meaning: "Every window of this app counts as the current task, not just this one.",
        example: "This whole app is part of it",
        phrases: ["whole app", "entire app", "every window", "all windows", "all of this app",
                  "whole site", "entire site", "every page", "all of this site"],
        available: { $0.current != nil },
        make: { c, _ in c.current.map { (.same(wholeApp: true), "All of \(c.place.scopeName) is \($0.name)") } })

    static let done = VoiceCommand(
        id: "done",
        meaning: "Finished the current task. Goes back to the first task they jumped from, if there is one.",
        example: "Done",
        phrases: ["done", "finished", "finish", "completed", "wrapped up", "im through"],
        available: { $0.current != nil },
        make: { c, _ in
            guard let current = c.current else { return nil }
            if let next = c.next { return (.finishAndReturn(next.id), "Done, next: \(next.name)") }
            return (.finish, "Done with \(current.name)")
        })

    static let resume = VoiceCommand(
        id: "resume",
        meaning: "Went back to one of the jumped-from tasks. Put its id in task_id. finished is true if they also said the current task is done.",
        example: "Back to the deck",
        phrases: ["back to", "go back", "going back", "went back", "return to", "returning to", "resume", "resuming",
                  "pick up", "picking up"],
        available: { !$0.jumpedFrom.isEmpty || $0.resume != nil },
        make: { c, args in
            guard let t = args.task else { return nil }
            if args.finished, c.current != nil { return (.finishAndReturn(t.id), "Done, back to \(t.name)") }
            return (.resume(t.id, bringForward: t.id != c.resume?.id), "Back to \(t.name)")
        })

    static let new = VoiceCommand(
        id: "new",
        meaning: "Started something else (\"moved on to\", \"quickly doing\", \"switched to\", \"got sidetracked by\"). task_name is a short to-do style name for it, 2 to 6 words, built from their words. finished is true if they also said the current task is done.",
        example: "I moved on to the invoice",
        phrases: ["moved on to", "moving on to", "move on to", "moved to", "switched to", "switching to", "switch to",
                  "jumped to", "now working on", "now doing", "now on", "quickly doing", "quickly answering",
                  "quickly checking", "quickly", "working on", "doing", "started", "starting", "new task"],
        available: { _ in true },
        make: { c, args in
            let name = (args.name ?? "").trimmed.capitalizedFirst
            guard !name.isEmpty else { return nil }
            if args.finished, let current = c.current { return (.finishAndStart(name), "Done with \(current.name), start \(name)") }
            return (.start(name), "Start \(name)")
        })

    /// Not "sidetracked": that means moving on to other real work, which is `new`.
    static let distracted = VoiceCommand(
        id: "distracted",
        meaning: "Looking back, the last stretch went on distractions (feeds, videos, shopping, chat) or little unimportant things. Not other real work: that is new. minutes is how far back, if they said.",
        example: "I got distracted for the last 20 minutes",
        phrases: ["distracted", "got distracted", "distraction", "procrastinating", "procrastinated",
                  "wasting time", "wasted time", "wasted", "goofing off", "scrolling", "nothing productive",
                  "not productive", "little things", "random stuff", "got lost", "rabbit hole"],
        available: { _ in true },
        make: { c, args in
            if let minutes = args.minutes, minutes > 0 {
                return (.distracted(since: Date().addingTimeInterval(-minutes * 60)), "Distracted for the last \((minutes * 60).hm)")
            }
            return (.distracted(since: nil), "Distracted since you left \(c.current?.name ?? "it")")
        })

    static let glance = VoiceCommand(
        id: "glance",
        meaning: "Only a quick look, nothing worth tracking. Don't ask about this window for a while.",
        example: "Just a glance",
        phrases: ["glance", "just looking", "just checking", "quick look", "just a sec", "one sec", "one second",
                  "just a second", "never mind", "nevermind", "nothing", "ignore this", "ignore it", "ignore"],
        available: { _ in true },
        make: { _, _ in (.glance, "Just a glance") })

    static let ignoreForNow = VoiceCommand(
        id: "ignore_for_now",
        meaning: "Don't ask about this app while the current task is their task; ask again once it's done.",
        example: "Skip this app for now",
        phrases: ["ignore for now", "ignore it for now", "ignore this app for now", "ignore the app for now",
                  "ignore while", "ignore it while", "ignore this app while", "ignore for this task",
                  "skip this app", "skip the app", "skip this site", "skip the site", "skip it for now", "skip for now", "dont ask while", "not while im"],
        available: { $0.current != nil },
        make: { c, _ in c.current.map { (.ignoreForNow, "Skip \(c.place.scopeName) while on \($0.name)") } })

    static let ignoreApp = VoiceCommand(
        id: "ignore_app",
        meaning: "Never ask about this app again.",
        example: "Ignore this app",
        phrases: ["ignore this app", "ignore the app", "ignore app", "ignore this whole app", "ignore the whole app",
                  "ignore this site", "ignore the site", "ignore this whole site",
                  "never ask", "dont ask", "stop asking"],
        available: { _ in true },
        make: { c, _ in (.ignoreApp, "Never ask about \(c.place.scopeName)") })

    static let sleep = VoiceCommand(
        id: "sleep",
        meaning: "Quiet Sidetrack for a while: no check-ins (\"go to sleep\", \"leave me alone for an hour\"). minutes is how long, if they said; 1440 for the rest of the day.",
        example: "Sleep for an hour",
        phrases: ["go to sleep", "going to sleep", "sleep", "snooze", "be quiet", "quiet", "shh", "shush",
                  "leave me alone", "do not disturb", "dont disturb", "stop checking", "mute"],
        available: { !$0.asleep },
        make: { _, args in
            let until: Date
            if let m = args.minutes, m >= 1440 {
                until = SleepLength.today.end()
            } else if let m = args.minutes, m > 0 {
                until = Date().addingTimeInterval(m * 60)
            } else {
                until = Prefs.sleepDefault.end()
            }
            return (.sleep(until: until), "Sleep \(SleepLength.text(until: until))")
        })

    static let wake = VoiceCommand(
        id: "wake",
        meaning: "Sidetrack is asleep and they want check-ins back (\"wake up\", \"start checking again\").",
        example: "Wake up",
        // Not "I'm back": "I'm back to the deck" is going back to a task.
        phrases: ["wake up", "wake", "awake", "start checking", "unmute", "unsnooze"],
        // Said while awake it does nothing, which beats starting a task called "Wake up".
        available: { _ in true },
        make: { c, _ in (.wake, c.asleep ? "Wake up" : "Already awake") })

    static let unclear = VoiceCommand(
        id: "unclear",
        meaning: "You can't tell. Prefer this over guessing.",
        example: "",
        phrases: [],
        available: { _ in true },
        make: { _, _ in nil })
}
