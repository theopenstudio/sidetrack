import AppKit
import Carbon.HIToolbox
import SwiftUI

struct CheckIn {
    var place: Place
    var current: FocusTask?
    /// A parked task this place belongs to, or the one the AI thinks you went back to.
    var resume: FocusTask?
    var suggestion: String
    var read: AIRead?
    /// What you jumped away from, most recent first. Filled in when the check-in opens.
    var jumpedFrom: [FocusTask] = []
    /// Opened with the hotkey rather than by a switch.
    var manual = false
    /// When you got to this place. A break answered here started then, not when the question popped up.
    var arrivedAt = Date()
    /// Sleep mode is on. Filled in when the check-in opens.
    var asleep = false
    /// Sure enough you went back to `resume` to count down to switching, rather than ask.
    var autoBack = false
    /// A task just took over as the current one (Done, another task clicked, something new started): the mini block
    /// shows it for a few seconds.
    var nowOn: FocusTask?

    var verdict: String { read?.verdict ?? "" }
    /// Parked tasks other than the one this window or the AI already points to.
    var others: [FocusTask] { jumpedFrom.filter { $0.id != resume?.id } }
    var shownOthers: [FocusTask] { others }
    /// Where "Done" takes you.
    var next: FocusTask? { resume ?? others.first }

    /// Answers in on-screen order. The digit keys 1–9 pick them.
    func options(wholeApp: Bool) -> [CheckInAction] {
        var list: [CheckInAction] = []
        if current != nil {
            list.append(.same(wholeApp: wholeApp))
            list.append(next.map { .finishAndReturn($0.id) } ?? .finish)
        }
        if !suggestion.isEmpty { list.append(.start(suggestion)) }
        if let resume { list.append(.resume(resume.id, bringForward: false)) }
        for t in shownOthers { list.append(.resume(t.id, bringForward: true)) }
        return list
    }

    /// What Return does when nothing is typed: the highlighted answer, if there is one.
    func primary(wholeApp: Bool) -> CheckInAction? {
        if let resume { return .resume(resume.id, bringForward: false) }
        if !suggestion.isEmpty { return .start(suggestion) }
        if verdict == "new" || verdict == "break" { return nil }
        if current != nil { return .same(wholeApp: wholeApp) }
        return nil
    }

    var stillOnIsPrimary: Bool { resume == nil && verdict != "new" && verdict != "break" }
}

enum CheckInAction: Equatable {
    case same(wholeApp: Bool)
    case resume(UUID, bringForward: Bool)
    case finishAndReturn(UUID)
    /// Done, with nothing waiting to go back to.
    case finish
    case start(String)
    case finishAndStart(String)
    case glance
    /// Distracted, looking back: the time since then (nil: since you left the task's windows) wasn't on task.
    case distracted(since: Date?)
    /// Never ask about this app.
    case ignoreApp
    /// Don't ask about this app while the current task is the task.
    case ignoreForNow
    /// Sleep mode: no check-ins until then.
    case sleep(until: Date)
    case wake
}

/// An answer heard by voice, waiting a few seconds to lock in so you can take it back.
struct PendingAnswer {
    let heard: String
    let action: CheckInAction
    let label: String
    let deadline: Date
    /// The whole wait, for the bar that runs down.
    let total: Double
    /// Sidetrack is about to do it on its own (something distracting the AI saw, or going back to a task), rather than
    /// something you said.
    var auto = false
    /// Not a countdown to anything: the mini block saying which task just took over, then going away.
    var notice = false

    /// Counting down to switching back to a task, rather than to marking Distracted.
    var isBack: Bool {
        if case .resume = action { return true }
        return false
    }
}

/// The open question, its answers, and the keyboard and voice input for it.
/// StatusBar owns the window it appears in.
@MainActor
final class CheckInController: ObservableObject {
    static let shared = CheckInController()

    @Published private(set) var item: CheckIn? {
        didSet { syncEscape() }
    }
    @Published var draft = ""
    @Published var wholeApp = false
    /// The Distracted circle beside the bar was clicked: the panel asks since when.
    @Published var pickDistracted = false
    /// True while the panel has the keyboard, so the shortcuts work.
    @Published var hasKeys = false
    /// Another field in the panel (feedback) has the keyboard, so keys are not answers.
    var keysElsewhere = false {
        didSet { syncEscape() }
    }
    @Published private(set) var listening = false
    /// Voice mode heard something and is working out what it means.
    @Published private(set) var thinking = false
    /// Voice mode's answer, counting down to lock in.
    @Published private(set) var pending: PendingAnswer?
    /// Said after voice mode couldn't place what you said.
    @Published private(set) var voiceHint: String?
    /// Bumped to move keyboard focus into the name field.
    @Published private(set) var focusTick = 0
    /// The mic is held down (button or shortcut): letting go ends it.
    @Published private(set) var held = false
    /// The AI is reading the screen for the bar's guess, in a panel you opened yourself.
    @Published private(set) var guessing = false
    /// "No" on the bar's guess: the bar goes back to asking.
    @Published var guessDeclined = false

    /// The bar's guess at what you moved onto: back to something on Up next, or something new the AI named.
    enum Guess {
        case back(FocusTask)
        case new(String)
    }

    var guess: Guess? {
        guard let item, !guessDeclined else { return nil }
        if let back = item.resume { return .back(back) }
        if !item.suggestion.isEmpty { return .new(item.suggestion) }
        return nil
    }

    func acceptGuess() {
        switch guess {
        case .back(let task): handle(.resume(task.id, bringForward: false))
        case .new(let name): handle(.start(name))
        case nil: break
        }
    }

    var onPresent: ((_ focus: Bool) -> Void)?
    var onDismiss: (() -> Void)?

    private let dictation = Dictation()
    /// This round of listening reads what you say as an answer once you go quiet (voice mode).
    private var answering = false
    /// Stopped on purpose (esc, a click elsewhere): throw away what was heard.
    private var discard = false
    /// What you said when it was shortened into a new task's name; saved as that task's note.
    private var spokenNote: String?
    private var quietTimer: Task<Void, Never>?
    private var lockInTimer: Task<Void, Never>?

    var isShowing: Bool { item != nil }
    /// Someone is answering: don't swap the question out.
    var busy: Bool { hasKeys || listening || thinking || pending != nil }

    init() {
        dictation.onText = { [weak self] text in
            guard let self else { return }
            self.draft = text
            // While the mic is held, letting go ends it, not a pause.
            if self.answering, !self.holding { self.waitForQuiet(Prefs.voicePauseSeconds) }
        }
        dictation.onStop = { [weak self] in self?.heard() }
        dictation.onLevel = { VoiceMeter.shared.push($0) }
        dictation.onDenied = { [weak self] what in
            self?.voiceHint = "\(what) is off for Sidetrack. Allow it in System Settings."
            Self.openPrivacyPane(what)
        }
    }

    private static var openedPanes: Set<String> = []

    /// Takes you to the switch, once per launch: nothing else tells you why holding the key does nothing.
    private static func openPrivacyPane(_ what: String) {
        guard openedPanes.insert(what).inserted else { return }
        let pane = what == "The microphone" ? "Privacy_Microphone" : "Privacy_SpeechRecognition"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    func show(_ c: CheckIn, focus: Bool = false) {
        var c = c
        c.jumpedFrom = Store.shared.parked
        c.asleep = Store.shared.isAsleep
        Todoist.shared.refresh()
        reset()
        item = c
        // The AI's name for something new is its own answer in the panel; the bar stays yours to type in.
        draft = ""
        wholeApp = false
        // A countdown shows as the mini block rather than the full panel, so it starts before the panel is told.
        defer {
            onPresent?(focus)
            if focus { focusTick += 1 }
        }
        // The AI saw a feed or a video, or the window is on your Distracted list: count down to Distracted unless you stop it.
        if c.verdict == "break", c.current != nil, !c.manual, Prefs.autoDistractedSeconds > 0 {
            Log.write("distracted countdown \(Int(Prefs.autoDistractedSeconds))s")
            return countDown(.distracted(since: nil), label: "You seem distracted", wait: Prefs.autoDistractedSeconds)
        }
        // Back in a window of something you jumped away from: count down to switching to it unless you stop it.
        if c.autoBack, let back = c.resume, !c.manual, Prefs.autoResumeSeconds > 0 {
            Log.write("back countdown to \"\(back.name)\" \(Int(Prefs.autoResumeSeconds))s")
            return countDown(.resume(back.id, bringForward: false), label: "Back to \(back.name)", wait: Prefs.autoResumeSeconds)
        }
        // A task just took over: say which, then go away.
        if let now = c.nowOn {
            Log.write("now on \"\(now.name)\" \(Int(Prefs.autoResumeSeconds))s")
            return countDown(.glance, label: "Now on \(now.name)", wait: Prefs.autoResumeSeconds, notice: true)
        }
        // Auto-listen only when no call or meeting already has the mic.
        if Prefs.voiceMode, Prefs.voiceAutoListen, !c.manual {
            if Microphone.busyElsewhere { Log.write("voice: mic in use elsewhere, not listening") } else { listen() }
        }
    }

    // MARK: The shortcut: tap to type, hold to talk

    /// This press of the shortcut turned into talking (held past `Prefs.holdDelay`).
    private var keyTalking = false
    /// The press was cancelled with esc while held: its release does nothing.
    private var keyIgnoreUp = false
    private var keyHold: Task<Void, Never>?

    /// Key down. The panel opens at once; a quick tap then takes the keyboard, and holding starts listening.
    func hotKeyDown() {
        Log.write("hotkey down")
        keyTalking = false
        keyIgnoreUp = false
        if !isShowing { openManual(focus: false) }
        keyHold?.cancel()
        keyHold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Prefs.holdDelay))
            guard !Task.isCancelled, let self else { return }
            self.keyTalking = true
            self.beginHold()
        }
    }

    /// Key up. After a hold, that is "send it". After a tap, type (or lock in the answer that is waiting).
    func hotKeyUp() {
        Log.write("hotkey up, \(keyTalking ? "after a hold" : "a tap")")
        keyHold?.cancel()
        keyHold = nil
        if keyIgnoreUp { keyIgnoreUp = false; return }
        if keyTalking {
            keyTalking = false
            return endHold()
        }
        // The panel may have closed while the key was down (a click elsewhere): then there is nothing to type into.
        guard isShowing else { return }
        // A tap is "I'll answer myself": it stops the AI's countdown, but sends a spoken answer.
        if let p = pending {
            if p.auto { cancelPending() } else { return lockIn() }
        }
        onPresent?(true)
        focusTick += 1
    }

    /// The panel opened by you (the icon or the shortcut) rather than by a switch. Same panel as a popped-up check-in.
    func openManual(focus: Bool) {
        let store = Store.shared
        let place = store.place ?? Place(bundleID: "unknown", appName: "Your Mac", title: "")
        let owner = store.owner(of: place)
        show(CheckIn(place: place, current: store.current, resume: owner?.status == .parked ? owner : nil,
                     suggestion: "", read: nil, manual: true), focus: focus)
        guessFromScreen(place)
    }

    /// A panel you opened yourself in a window no task owns: read the screen so the bar can offer a guess,
    /// the same one a check-in that popped up would have.
    private func guessFromScreen(_ place: Place) {
        let store = Store.shared
        guard item?.resume == nil, store.current?.owns(place) != true, !store.isAsleep, AIClient.shared.isReady else { return }
        let opened = item?.arrivedAt
        guessing = true
        Task {
            let read = await AIClient.shared.read(place: place, bounds: nil, current: store.current, parked: store.parked)
            // Closed, or another question took its place, while the AI was reading.
            guard let c = item, c.manual, c.arrivedAt == opened, c.place == place else { return }
            guessing = false
            guard let read else { return }
            if read.verdict == "parked", let id = read.parked_id.flatMap(UUID.init(uuidString:)),
               let t = store.task(id), t.status == .parked {
                item?.resume = t
            } else if read.verdict == "new", let name = read.task_name?.trimmed, !name.isEmpty {
                item?.suggestion = name
            }
            item?.read = read
        }
    }

    /// The mic button is push to talk: held long enough it listens, and letting go uses what was heard.
    /// A plain click types instead (or stops listening, if it already was).
    private var holding = false {
        didSet { held = holding }
    }
    /// Letting go acts on what was said (`Prefs.holdToTalkSubmits`) rather than leaving it in the field.
    private var submitOnRelease = false

    func beginHold() {
        guard !listening else { return }
        holding = true
        listen()
        quietTimer?.cancel()
        if Prefs.holdToTalkSubmits, item != nil {
            answering = true
            submitOnRelease = true
        }
    }

    func endHold() {
        if holding {
            holding = false
            stopListening()
        } else if listening {
            stopListening()
        } else {
            focusField()
        }
    }

    /// Checks off a task in Up next without switching to it. The check-in stays open.
    func completeQueued(_ id: UUID) {
        Store.shared.complete(id)
        item?.jumpedFrom.removeAll { $0.id == id }
        if item?.resume?.id == id { item?.resume = nil }
    }

    /// Not today: off Up next and into your to-do app's Inbox. The check-in stays open.
    func later(_ id: UUID) {
        Store.shared.later(id)
        item?.jumpedFrom.removeAll { $0.id == id }
        if item?.resume?.id == id { item?.resume = nil }
    }

    /// Up next, dragged into a new order (`ids`, first to last). The check-in stays open and shows it.
    func reorderQueued(_ ids: [UUID]) {
        Store.shared.reorderUpNext(ids)
        guard let shown = item?.jumpedFrom else { return }
        let byID = Dictionary(shown.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        item?.jumpedFrom = ids.compactMap { byID[$0] } + shown.filter { !ids.contains($0.id) }
    }

    /// Queues a task from your to-do list at the end of Up next. The check-in stays open and shows it.
    func queue(_ todo: TodoItem) {
        guard let t = Store.shared.queue(todo.name, link: .todoist(todo.id)) else { return }
        item?.jumpedFrom.append(t)
    }

    /// Moves keyboard focus into the name field under the panel.
    func focusField() { focusTick += 1 }

    /// The AI's name for the new task, put in the bar to fix before starting it.
    func editSuggestion() {
        guard let name = item?.suggestion, !name.isEmpty else { return }
        draft = name
        onPresent?(true)
        focusTick += 1
    }

    func close() {
        reset()
        item = nil
        draft = ""
        onDismiss?()
    }

    /// Stops listening and any answer in flight, without acting on them.
    private func reset() {
        pickDistracted = false
        guessDeclined = false
        guessing = false
        discard = true
        dictation.cancel()
        discard = false
        listening = false
        answering = false
        thinking = false
        voiceHint = nil
        holding = false
        submitOnRelease = false
        quietTimer?.cancel()
        lockInTimer?.cancel()
        pending = nil
        spokenNote = nil
        keyTalking = false
        keyHold?.cancel()
        VoiceMeter.shared.reset()
    }

    /// Esc while talking: drop what was heard and keep the panel open to type.
    private func cancelTalking() {
        quietTimer?.cancel()
        discard = true
        dictation.cancel()
        discard = false
        listening = false
        thinking = false
        answering = false
        holding = false
        submitOnRelease = false
        // The key may still be down; its release must not send anything.
        keyIgnoreUp = keyTalking
        keyTalking = false
        draft = ""
    }

    private func listen() {
        guard !listening else { return }
        lockInTimer?.cancel()
        pending = nil
        spokenNote = nil
        voiceHint = nil
        draft = ""
        listening = true
        VoiceMeter.shared.reset()
        answering = Prefs.voiceMode && item != nil
        dictation.start()
        // Nothing said in a few seconds: stop, so the mic isn't left on.
        if answering { waitForQuiet(6) }
    }

    /// Stop listening and use what was heard. The recognizer gets a moment for your last words.
    func stopListening() {
        quietTimer?.cancel()
        guard listening else { return }
        listening = false
        thinking = true
        dictation.stop()
    }

    private func waitForQuiet(_ seconds: Double) {
        quietTimer?.cancel()
        quietTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stopListening()
        }
    }

    /// Listening ended. In voice mode, read what was said; otherwise it's a task name to start with ↩.
    private func heard() {
        quietTimer?.cancel()
        listening = false
        thinking = false
        let wasAnswering = answering
        answering = false
        guard !discard, let c = item else { return }
        let text = draft.trimmed
        guard wasAnswering, !text.isEmpty else {
            submitOnRelease = false
            focusTick += 1
            return
        }
        Log.write("voice heard \"\(text)\"")
        if let (action, label) = VoiceIntent.parse(text, c) { return propose(action, label, heard: text) }
        guard AIClient.shared.canInterpret else { return fallback(text, c) }
        thinking = true
        Task {
            let read = await AIClient.shared.interpret(text, c)
            guard thinking, let now = item, now.place == c.place else { return }
            thinking = false
            if let read, let (action, label) = VoiceIntent.answer(read, heard: text, now) {
                propose(action, label, heard: text)
            } else {
                fallback(text, now)
            }
        }
    }

    /// Couldn't tell. Held and let go means "send it", so it becomes a new task with the take-it-back seconds. Otherwise
    /// a few words are probably a task name, and more than that is left for you to fix.
    private func fallback(_ text: String, _ c: CheckIn) {
        if submitOnRelease || text.split(separator: " ").count <= 6 {
            let name = Self.taskName(from: text)
            // The sentence you said stays with the task; only its name is shortened.
            spokenNote = name.lowercased() == text.trimmed.lowercased() ? nil : text.trimmed
            propose(.start(name), "Start \(name)", heard: text)
        } else {
            submitOnRelease = false
            voiceHint = "Didn't catch that. Pick an answer, or ↩ to start it as a task."
            focusTick += 1
        }
    }

    /// The task a spoken sentence names: "um, now I'm going to work out" is "Work out". Lead-ins and filler come off the
    /// front, "now" and "real quick" off the end. Never returns empty; with nothing left it is what you said.
    nonisolated static func taskName(from text: String) -> String {
        func bare(_ w: String) -> String { w.lowercased().replacingOccurrences(of: "’", with: "'").filter { $0.isLetter || $0 == "'" } }
        let filler: Set<String> = ["um", "uh", "umm", "uhh", "er", "erm", "hmm", "so", "okay", "ok", "alright", "well", "like",
                                   "now", "then", "just", "also", "and", "actually"]
        let leadIns: [[String]] = [
            ["i'm", "going", "to"], ["im", "going", "to"], ["i", "am", "going", "to"], ["i'm", "gonna"], ["im", "gonna"],
            ["i'm", "about", "to"], ["im", "about", "to"], ["i'm", "working", "on"], ["im", "working", "on"],
            ["i", "am", "working", "on"], ["i'm", "doing"], ["im", "doing"], ["i", "need", "to"], ["i", "have", "to"],
            ["i", "gotta"], ["i", "want", "to"], ["i", "will"], ["i'll"], ["let", "me"], ["let's"], ["lets"], ["time", "to"],
            ["going", "to"], ["gonna"], ["about", "to"], ["i'm"], ["im"],
        ]
        let tails: [[String]] = [["right", "now"], ["real", "quick"], ["for", "a", "bit"], ["quickly"], ["now"], ["please"]]
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var changed = true
        while changed, words.count > 1 {
            changed = false
            let keys = words.map(bare)
            if filler.contains(keys[0]) { words.removeFirst(); changed = true; continue }
            if let lead = leadIns.first(where: { keys.count > $0.count && Array(keys.prefix($0.count)) == $0 }) {
                words.removeFirst(lead.count); changed = true
            }
        }
        for tail in tails {
            let keys = words.map(bare)
            if words.count > tail.count, Array(keys.suffix(tail.count)) == tail { words.removeLast(tail.count); break }
        }
        let name = words.joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return (name.isEmpty ? text.trimmed : name).capitalizedFirst
    }

    private func propose(_ action: CheckInAction, _ label: String, heard: String) {
        // Held and let go is "send it", with a few seconds to take it back (0 in Settings: no wait).
        let held = submitOnRelease
        submitOnRelease = false
        let wait = held ? Prefs.undoSeconds : Prefs.lockInSeconds
        if held, wait <= 0 {
            Log.write("voice (held) does \(label)")
            return handle(action)
        }
        pending = PendingAnswer(heard: heard, action: action, label: label,
                                deadline: Date().addingTimeInterval(wait), total: wait)
        Log.write("voice proposes \(label)")
        lockInTimer?.cancel()
        lockInTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.lockIn()
        }
    }

    /// When you drifted off the current task: the end of its last stretch, or arriving here if you were still on it.
    func leftTask(_ c: CheckIn) -> Date {
        let store = Store.shared
        guard let id = c.current?.id, store.s.openSession?.taskID != id else { return c.arrivedAt }
        let lastEnd = store.todaySessions.filter { $0.taskID == id }.compactMap(\.end).max()
        return min(lastEnd ?? c.arrivedAt, c.arrivedAt)
    }

    /// Do voice mode's answer now.
    func lockIn() {
        guard let p = pending else { return }
        handle(p.action)
    }

    /// Not that: keep what was said in the field to fix, start it, or pick another answer.
    /// For Sidetrack's own countdown, nothing is done and the question stays up to answer.
    func cancelPending() {
        guard let p = pending else { return }
        lockInTimer?.cancel()
        pending = nil
        spokenNote = nil
        if p.auto {
            Log.write(p.isBack ? "not back" : "not distracted")
            return
        }
        draft = p.heard
        focusTick += 1
    }

    /// Esc, from the panel or (grabbed) from any app: take back what is counting down, stop listening, or else
    /// close (the ✕), which on a popped-up check-in leaves that window alone for a few minutes.
    func escape() {
        guard item != nil else { return }
        if let p = pending, !p.auto { return cancelPending() }
        if listening || thinking { return cancelTalking() }
        handle(.glance)
    }

    /// Esc is taken from other apps for as long as a check-in that popped up on its own is showing, so it can be
    /// dismissed without clicking into it. A panel you opened yourself has the keyboard already. Released on close.
    private func syncEscape() {
        if let item, !item.manual, !keysElsewhere { HotKey.shared.grabEscape() } else { HotKey.shared.releaseEscape() }
    }

    /// Sidetrack's own answer, done when the bar runs out unless esc or a switch stops it first.
    /// It shows as the mini block (`showsMini`) until you click it open.
    private func countDown(_ action: CheckInAction, label: String, wait: Double, notice: Bool = false) {
        pending = PendingAnswer(heard: "", action: action, label: label,
                                deadline: Date().addingTimeInterval(wait), total: wait, auto: true, notice: notice)
        lockInTimer?.cancel()
        lockInTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            self?.lockIn()
        }
    }

    /// Sidetrack's own countdown is running: the small block under the icon shows instead of the full panel.
    var showsMini: Bool { pending?.auto == true }

    /// The mini block was clicked: stop its countdown and open the full panel to answer yourself.
    func expand() {
        guard showsMini else { return }
        cancelPending()
        onPresent?(true)
        focusTick += 1
    }

    /// Done from outside the panel (the Dock menu, the dashboard): finish the current task and go to the next one.
    func finishCurrent() {
        guard Store.shared.current != nil else { return }
        if isShowing { close() }
        swap { Store.shared.finishAndReturn() }
    }

    /// Runs a change that may replace the current task, then shows the mini block for the one that took over.
    func swap(_ change: () -> Void) {
        let before = Store.shared.current?.id
        change()
        taskTookOver(from: before)
    }

    /// The mini block for the task now in place, when it isn't the one that was. Not when the wait is 0.
    private func taskTookOver(from old: UUID?) {
        let store = Store.shared
        guard Prefs.autoResumeSeconds > 0, let now = store.current, now.id != old else { return }
        let place = store.place ?? Place(bundleID: "unknown", appName: "Your Mac", title: "")
        show(CheckIn(place: place, current: now, resume: nil, suggestion: "", read: nil, nowOn: now))
    }

    func handle(_ action: CheckInAction) {
        guard let c = item else { return }
        let store = Store.shared
        let doing = c.read?.doing
        // Sidetrack's own "Back to" ending is already its own announcement.
        let before = store.current?.id
        let wasAuto = pending?.auto == true
        switch action {
        case .same(let wholeApp):
            if let current = store.current {
                store.attach(c.place, to: current.id, wholeApp: wholeApp)
                if let doing { store.setNote(current.id, doing) }
                // It was part of the task all along: count it from when you got here.
                store.claim(since: c.arrivedAt)
            }
        case .resume(let id, let bringForward):
            store.resume(id, bringForward: bringForward)
            // Only claim this window for the task when you are actually back in it here.
            if !bringForward {
                store.attach(c.place, to: id)
                if let doing { store.setNote(id, doing) }
                store.claim(since: c.arrivedAt)
            }
        case .finishAndReturn(let id):
            store.finishAndReturn(to: id)
        case .finish:
            if let current = store.current { store.complete(current.id) }
        case .start(let name):
            guard !name.trimmed.isEmpty else { return }
            store.start(name, at: c.place, note: spokenNote ?? doing)
            store.claim(since: c.arrivedAt)
        case .finishAndStart(let name):
            guard !name.trimmed.isEmpty else { return }
            if let current = store.current { store.complete(current.id) }
            store.start(name, at: c.place, note: spokenNote ?? doing)
            store.claim(since: c.arrivedAt)
        case .glance:
            // Closing a panel you opened yourself isn't a reason to stop asking here, nor is dismissing the mini block.
            if !c.manual, c.nowOn == nil { store.snoozed[c.place.key] = Date().addingTimeInterval(Prefs.glanceMinutes * 60) }
        case .distracted(let since):
            // Whatever the task was credited with since then comes off; the clock keeps going from now.
            store.distracted(since: since ?? leftTask(c))
            store.snoozed[c.place.key] = Date().addingTimeInterval(Prefs.distractedQuietMinutes * 60)
        case .ignoreApp:
            store.ignore(c.place.scope)
        case .ignoreForNow:
            if let current = store.current { store.ignoreForNow(c.place.scope, task: current.id) } else { store.ignore(c.place.scope) }
        case .sleep(let until):
            store.sleep(until: until)
        case .wake:
            store.wake()
        }
        Log.write("answer \(action) at \(c.place.label)")
        close()
        if !wasAuto { taskTookOver(from: before) }
    }

    /// Keys while the panel has the keyboard. Returns true when the key was used.
    func handleKey(_ e: NSEvent) -> Bool {
        guard let item, !keysElsewhere else { return false }
        if pending != nil {
            switch Int(e.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter: lockIn(); return true
            case kVK_Escape: escape(); return true
            // Typing means you want to say it yourself.
            default: cancelPending(); return false
            }
        }
        let empty = draft.trimmed.isEmpty
        switch Int(e.keyCode) {
        case kVK_Escape:
            escape()
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !draft.trimmed.isEmpty {
                handle(.start(draft))
            } else if listening || thinking {
                cancelTalking()
            } else if let primary = item.primary(wholeApp: wholeApp) {
                handle(primary)
            }
            return true
        default:
            break
        }
        if e.modifierFlags.contains(.command), let key = e.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "s": handle(.distracted(since: nil)); return true
            case "i": handle(e.modifierFlags.contains(.shift) || item.current == nil ? .ignoreApp : .ignoreForNow); return true
            default: return false
            }
        }
        if empty, !listening, let typed = e.characters, let n = Int(typed), n >= 1 {
            let options = item.options(wholeApp: wholeApp)
            if n <= options.count {
                handle(options[n - 1])
                return true
            }
        }
        return false
    }
}

/// Top to bottom: the app you're in with Ignore under it, "Currently" with your task in a gray box, Distracted,
/// then Up next. Typing or saying something new happens in the bar under the panel (`NewTaskBar`).
struct CheckInView: View {
    @ObservedObject var controller: CheckInController
    /// Ignore was clicked: for this task only, or always.
    @State private var pickIgnore = false
    /// The done circle was clicked: it shows a check for a moment before the panel closes.
    @State private var finishing = false
    /// The pointer is over Ignore, or over the done circle.
    @State private var hoverIgnore = false
    @State private var hoverDone = false

    var body: some View {
        if let item = controller.item {
            content(item)
                .onChange(of: item.arrivedAt) { controller.pickDistracted = false; pickIgnore = false }
                .onChange(of: pickIgnore) { if pickIgnore { controller.pickDistracted = false } }
                .onChange(of: controller.pickDistracted) { if controller.pickDistracted { pickIgnore = false } }
        }
    }

    private func content(_ item: CheckIn) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header(item)
            if pickIgnore || controller.pickDistracted || item.verdict == "break" { quickActions(item) }
            // Sidetrack's own countdowns are the mini block (`MiniBlock`); what you said counts down here.
            if let p = controller.pending, !p.auto { heardCard(p) }
            if item.resume != nil || !item.others.isEmpty { upNext(item) }
        }
        .padding(18)
    }

    private func header(_ item: CheckIn) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Ignore sits right under the app it is about.
            VStack(spacing: 4) {
                AppIcon(bundleID: item.place.bundleID).frame(width: 30, height: 30)
                RoundButton(icon: "eye.slash", label: "Ignore", tint: Tint.purple, size: 22, filled: pickIgnore,
                            help: "Stop asking about \(item.place.scopeName): for this task, or always",
                            highlighted: hoverIgnore && !pickIgnore) {
                    pickIgnore.toggle()
                }
                .modifier(PointerOnHover(hovering: $hoverIgnore))
                .animation(.easeOut(duration: 0.12), value: hoverIgnore)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("Currently").font(.title3.weight(.semibold))
                if let current = item.current {
                    currentTask(item, current)
                } else {
                    Text("Nothing. Pick one below or name it under the panel.").font(.callout).foregroundStyle(.secondary)
                }
                Text(subline(item))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            // The way out. On a check-in that popped up on its own it means carry on, and that window is left alone for
            // a while; esc does the same from any app.
            RoundButton(icon: "xmark", size: 24,
                        help: item.manual ? "Close (esc)" : "Close: carry on, and don't ask about this window for a while (esc)") {
                controller.handle(.glance)
            }
        }
    }

    /// The task you're on, the only thing in a gray box. Click it (or ↩) to keep going here; its circle marks it done.
    private func currentTask(_ item: CheckIn, _ current: FocusTask) -> some View {
        let doneAction: CheckInAction = item.next.map { .finishAndReturn($0.id) } ?? .finish
        let time = Store.shared.timeToday(current.id).hm
        return HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { finishing = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                    finishing = false
                    controller.handle(doneAction)
                }
            } label: {
                // Empty at rest; under the pointer it turns into the green check Up next's rows use.
                Image(systemName: finishing ? "checkmark.circle.fill" : hoverDone ? "checkmark.circle" : "circle")
                    .font(.system(size: 19))
                    .foregroundStyle(finishing || hoverDone ? Tint.green : Color.secondary)
                    .scaleEffect(hoverDone && !finishing ? 1.12 : 1)
                    .contentShape(Circle())
            }
            .buttonStyle(Pressable())
            .focusEffectDisabled()
            .modifier(PointerOnHover(hovering: $hoverDone))
            .animation(.easeOut(duration: 0.12), value: hoverDone)
            .tip(item.next.map { "Mark it done, then \($0.name)" } ?? "Mark it done")
            Button { controller.handle(.same(wholeApp: controller.wholeApp)) } label: {
                TaskChip(name: current.name, large: true)
            }
            .buttonStyle(Pressable())
            .focusEffectDisabled()
            .tip((item.stillOnIsPrimary ? "Still on it (↩): " : "Still on it: ") + (controller.wholeApp ? "\(item.place.everyInScope) counts for it"
                                                                  : "this window counts for it"))
            .contextMenu {
                Toggle("\(item.place.everyInScope.prefix(1).uppercased() + item.place.everyInScope.dropFirst()) counts for \(current.name)", isOn: $controller.wholeApp)
            }
            Text(time).font(.caption).foregroundStyle(.secondary).monospacedDigit().fixedSize()
        }
    }

    /// Where you are, or what the AI saw there.
    private func subline(_ item: CheckIn) -> String {
        if let doing = item.read?.doing, !doing.isEmpty { return "Now: \(doing)" }
        return item.place.title.isEmpty ? item.place.appName : "Now: \(item.place.appName) · \(item.place.title)"
    }

    /// What you jumped from, plain rows. Click one to switch to it; hover for a check to mark it done without switching.
    private func upNext(_ item: CheckIn) -> some View {
        var rows: [(task: FocusTask, here: Bool)] = []
        if let r = item.resume { rows.append((r, true)) }
        rows += item.others.map { ($0, false) }
        let canLater = Todoist.shared.offered
        let list = UpNextList(
            rows: rows.map { row in
                UpNextList.Item(id: row.task.id,
                                name: row.task.name,
                                detail: row.here ? "this window belongs to it" + (row.task.note.map { " · \($0)" } ?? "") : leftOff(row.task),
                                pinned: row.here,
                                open: { controller.handle(.resume(row.task.id, bringForward: !row.here)) },
                                done: { controller.completeQueued(row.task.id) },
                                later: canLater ? { controller.later(row.task.id) } : nil)
            },
            move: { controller.reorderQueued($0) })
        return VStack(alignment: .leading, spacing: 4) {
            SectionTitle("Up next")
            if rows.count > 6 {
                ScrollView { list }.frame(height: 6 * UpNextRow.height)
            } else {
                list
            }
        }
    }

    private func leftOff(_ t: FocusTask) -> String {
        var parts = [t.parkedAt.map { "left \(Date().timeIntervalSince($0).hm) ago" } ?? (t.link != nil ? "from your to-do list" : "queued")]
        if let note = t.note { parts.append(note) }
        return parts.joined(separator: " · ")
    }

    /// What was heard and is about to be done. It becomes final when the bar runs out; until then ✕ or esc
    /// takes it back and puts what you said in the field to fix. Sidetrack's own countdowns are `MiniBlock`.
    private func heardCard(_ p: PendingAnswer) -> some View {
        let tint = p.isBack ? Tint.green : Tint.blue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: p.isBack ? "arrow.uturn.backward" : "waveform").foregroundStyle(tint).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.label).fontWeight(.semibold).lineLimit(2)
                    Text("“\(p.heard)”").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                RoundButton(icon: "checkmark", tint: tint, size: 26, filled: true, help: "Do it now (↩)") {
                    controller.lockIn()
                }
                RoundButton(icon: "xmark", size: 26, help: "Not that (esc). What you said goes in the field to fix") {
                    controller.escape()
                }
            }
            RunDown(pending: p, tint: tint) { "Final in \($0)s · esc to take it back" }
        }
        .padding(12)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
    }

    /// The small answers that open under the header: Ignore's choice, and Distracted's "since when"
    /// (its circle sits beside the bar under the panel, see `NewTaskBar`).
    private func quickActions(_ item: CheckIn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if pickIgnore { ignoreChoice(item) }
            // The AI saw a feed, video, shopping or a personal chat, or the window is on your Distracted list.
            if item.verdict == "break", !controller.pickDistracted, controller.pending?.auto != true {
                Text("Looks distracting. The 🌀 beside the bar marks it Distracted").font(.caption).foregroundStyle(.secondary)
            }
            if controller.pickDistracted { distractedSince(item) }
        }
    }

    /// Ignore this app while on the current task (it goes when the task does), or for good.
    private func ignoreChoice(_ item: CheckIn) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Stop asking about \(item.place.scopeName)").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                if let current = item.current {
                    QuickAction(icon: "clock", title: "While on \(current.name)", tint: Tint.purple, filled: true,
                                help: "Only while this is your task. Finish it and Sidetrack asks again (⌘I)") {
                        controller.handle(.ignoreForNow)
                    }
                }
                QuickAction(icon: "eye.slash", title: "Always", tint: Tint.purple, filled: item.current == nil,
                            help: "Never ask about \(item.place.scopeName). Undo in Settings, Ignored apps (⇧⌘I)") {
                    controller.handle(.ignoreApp)
                }
            }
        }
    }

    /// Since when? The last stretch off the task, or further back when you only notice later.
    private func distractedSince(_ item: CheckIn) -> some View {
        let left = controller.leftTask(item)
        let drift = Date().timeIntervalSince(left)
        let earlier: [TimeInterval] = [300, 900, 1800, 3600].filter { $0 > drift + 60 }
        return VStack(alignment: .leading, spacing: 6) {
            Text(item.current.map { "Distracted from \($0.name) since" } ?? "Distracted since")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                pill(drift < 60 ? "Now" : item.manual ? "\(drift.hm) ago" : "I left it, \(drift.hm) ago", filled: true) {
                    controller.handle(.distracted(since: left))
                }
                ForEach(earlier, id: \.self) { ago in
                    pill("\(ago.hm) ago", filled: false) {
                        controller.handle(.distracted(since: Date().addingTimeInterval(-ago)))
                    }
                }
            }
        }
    }

    private func pill(_ label: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(filled ? Color.white : Tint.red)
                .background(Pane(shape: Capsule(), tint: filled ? Tint.red : nil))
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
    }
}

/// A small pill for the quick answers at the top of the panel.
struct QuickAction: View {
    let icon: String
    let title: String
    let tint: Color
    var filled = false
    var help: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .foregroundStyle(filled ? Color.white : tint)
            .background(Pane(shape: Capsule(), tint: filled ? tint : nil))
            .background(Capsule().fill(filled ? Color.clear : tint.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .tip(help)
    }
}

/// A task's name in a gray rounded box, like a variable: the same look wherever a task appears.
struct TaskChip: View {
    let name: String
    var onBlue = false
    var large = false

    var body: some View {
        Text(name)
            .font(.system(size: large ? 15 : 13, weight: large ? .semibold : .medium))
            // The big chip is the task you're on: show all of it, on two lines if it needs them.
            .lineLimit(large ? 2 : 1)
            .truncationMode(.middle)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, large ? 3 : 0)
            .frame(minHeight: large ? 26 : 22)
            .foregroundStyle(onBlue ? Color.white : Color.primary)
            .background(RoundedRectangle(cornerRadius: large ? 7 : 6, style: .continuous)
                .fill(onBlue ? Color.white.opacity(0.22) : Color.primary.opacity(0.08)))
    }
}

/// Up next as a column of rows. Dragging a row's grip moves it; the others slide aside to show where it will land.
/// A pinned row (the task this window belongs to) stays on top.
struct UpNextList: View {
    struct Item: Identifiable {
        let id: UUID
        let name: String
        let detail: String
        var pinned = false
        let open: () -> Void
        let done: () -> Void
        var later: (() -> Void)?
    }

    let rows: [Item]
    /// The new order of every row's id, called when a drag lets go somewhere new.
    let move: ([UUID]) -> Void
    @State private var dragged: (id: UUID, dy: CGFloat)?

    private static let gap: CGFloat = 2
    private var pitch: CGFloat { UpNextRow.height + Self.gap }

    /// Where the dragged row would land if let go now, kept below any pinned rows.
    private func target(from d: Int, dy: CGFloat) -> Int {
        let floor = rows.prefix { $0.pinned }.count
        return min(max(d + Int((dy / pitch).rounded()), floor), rows.count - 1)
    }

    private func offset(of i: Int) -> CGFloat {
        guard let dragged, let d = rows.firstIndex(where: { $0.id == dragged.id }) else { return 0 }
        let t = target(from: d, dy: dragged.dy)
        if i == d { return dragged.dy }
        if d < t, i > d, i <= t { return -pitch }
        if t < d, i >= t, i < d { return pitch }
        return 0
    }

    var body: some View {
        let movable = rows.filter { !$0.pinned }.count > 1
        VStack(spacing: Self.gap) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                let isDragged = dragged?.id == row.id
                UpNextRow(name: row.name, detail: row.detail, open: row.open, done: row.done, later: row.later,
                          drag: movable && !row.pinned ? { dy in drag(row.id, dy) } : nil,
                          dragging: isDragged)
                    .offset(y: offset(of: i))
                    .zIndex(isDragged ? 1 : 0)
                    .animation(isDragged ? nil : .snappy(duration: 0.16), value: offset(of: i))
            }
        }
    }

    private func drag(_ id: UUID, _ dy: CGFloat?) {
        if let dy { dragged = (id, dy); return }
        defer { dragged = nil }
        guard let dragged, let d = rows.firstIndex(where: { $0.id == id }) else { return }
        let t = target(from: d, dy: dragged.dy)
        guard t != d else { return }
        var ids = rows.map(\.id)
        ids.insert(ids.remove(at: d), at: t)
        var none = Transaction(animation: nil)
        none.disablesAnimations = true
        withTransaction(none) { move(ids) }
    }
}

/// A task in Up next: name and where you left it. Click it to switch; drag it anywhere to reorder. Hovering shows
/// Later (with a to-do app connected) and a check that marks it done.
struct UpNextRow: View {
    static let height: CGFloat = 46
    let name: String
    let detail: String
    let open: () -> Void
    let done: () -> Void
    var later: (() -> Void)?
    /// Called with how far the pointer has dragged the row, then with nil when let go. Nil: not movable.
    var drag: ((CGFloat?) -> Void)?
    var dragging = false
    @State private var hovering = false
    @State private var overButtons = false

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).fontWeight(.medium).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if hovering && !dragging {
                HStack(spacing: 8) {
                    if let later { LaterButton(action: later) }
                    DoneButton(action: done)
                }
                .onHover { overButtons = $0 }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background {
            if hovering || dragging { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(dragging ? 0.1 : 0.06)) }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
        .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { drag?($0.translation.height) }
            .onEnded { _ in drag?(nil) },
                 including: drag == nil ? .subviews : .all)
        .onHover { hovering = $0; if !$0 { overButtons = false } }
        // The row's own hint would otherwise show on top of the Later / done hints, since the buttons sit inside it.
        .tip(overButtons || dragging ? nil : drag == nil ? "Click to switch" : "Click to switch, drag to reorder")
    }
}

/// Pointing hand while the pointer is over, so a button reads as clickable.
private struct PointerOnHover: ViewModifier {
    @Binding var hovering: Bool

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onDisappear { if hovering { hovering = false; NSCursor.pop() } }
    }
}

/// "Later" in a row: an outline that fills and darkens under the pointer.
private struct LaterButton: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text("Later")
                .font(.caption.weight(.medium))
                .foregroundStyle(hover ? Color.primary : Color.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.primary.opacity(hover ? 0.14 : 0.04)))
                .overlay(Capsule().strokeBorder(Color.primary.opacity(hover ? 0.4 : 0.22)))
                .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .modifier(PointerOnHover(hovering: $hover))
        .animation(.easeOut(duration: 0.12), value: hover)
        .tip("Not today: send it to your Todoist Inbox")
    }
}

/// The check in a row: an outline that fills green and grows a little under the pointer.
private struct DoneButton: View {
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: hover ? "checkmark.circle.fill" : "checkmark.circle")
                .font(.system(size: 20))
                .foregroundStyle(Tint.green)
                .scaleEffect(hover ? 1.12 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .modifier(PointerOnHover(hovering: $hover))
        .animation(.easeOut(duration: 0.12), value: hover)
        .tip("Mark done")
    }
}
