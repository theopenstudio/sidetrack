import AppKit

/// Watches the front app and window. When you settle somewhere no task owns, it reads the screen and asks.
@MainActor
final class Watcher {
    private let store: Store
    private let ai: AIClient
    private let checkIn: CheckInController
    private var timer: Timer?

    private var place: Place?
    private var bounds: CGRect?
    private var since = Date()
    private var settled = false
    private var reading = false
    private var lastNoTaskAsk = Date.distantPast
    private var lastNoteRead = Date()
    private var lastSave = Date()
    private var lastHealthCheck = Date.distantPast
    private var lastTick = Date()
    /// The screen is locked or asleep.
    private var locked = false
    /// Sidetrack's own sleep mode was on last tick.
    private var wasAsleep = false

    /// System surfaces you pass through on the way somewhere. They never ask, and don't stop or start the clock.
    private static let neutral: Set<String> = [
        "com.apple.dock", "com.apple.Spotlight", "com.apple.notificationcenterui",
        "com.apple.controlcenter", "com.apple.UserNotificationCenter", "com.apple.systemuiserver",
    ]
    /// In front only while the Mac is locked or the screen saver runs: you're away.
    private static let awayApps: Set<String> = [
        "com.apple.loginwindow", "com.apple.ScreenSaver.Engine", "com.apple.SecurityAgent",
    ]

    init(store: Store, ai: AIClient, checkIn: CheckInController) {
        self.store = store
        self.ai = ai
        self.checkIn = checkIn
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // Locked, asleep or screen off is away, even if the last key press was a moment ago.
        let away: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                self?.locked = true
                self?.store.setIdle(true)
            }
        }
        let back: (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.locked = false } }
        let dist = DistributedNotificationCenter.default()
        dist.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main, using: away)
        dist.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: back)
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: away)
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: away)
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: back)
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: back)
    }

    private func tick() {
        let now = Date()
        if now.timeIntervalSince(store.now) >= 5 { store.now = now }
        store.rollDayIfNeeded()
        // Sleep ran out or you woke it: look at where you are as if you just got there.
        if let until = store.sleepUntil, until <= now { store.wake() }
        if wasAsleep, !store.isAsleep {
            since = now
            settled = false
        }
        wasAsleep = store.isAsleep
        if now.timeIntervalSince(lastSave) > 60 {
            lastSave = now
            store.heartbeat()
        }
        // Confirm the AI connection at launch and every 10 minutes, so a dead key or empty balance shows up.
        if now.timeIntervalSince(lastHealthCheck) > 600 {
            lastHealthCheck = now
            Task { await ai.checkHealth() }
        }

        // A long gap between ticks means the Mac was asleep: none of that counts.
        let gap = now.timeIntervalSince(lastTick)
        lastTick = now
        if gap > 30 { store.setIdle(true, since: now.addingTimeInterval(-gap)) }

        let front = NSWorkspace.shared.frontmostApplication
        let idleFor = Self.secondsIdle()
        if idleFor >= Prefs.idleMinutes * 60 {
            store.setIdle(true, since: now.addingTimeInterval(-idleFor))
            return
        }
        if locked || Self.awayApps.contains(front?.bundleIdentifier ?? "") {
            store.setIdle(true)
            return
        }
        if store.idle {
            store.setIdle(false)
            since = now
            settled = false
        }
        store.addActive(min(gap, 5))

        guard let app = front,
              let bundleID = app.bundleIdentifier,
              bundleID != Bundle.main.bundleIdentifier else { return }
        let window = WindowInfo.front(pid: app.processIdentifier)
        var here = Place(bundleID: bundleID, appName: app.localizedName ?? bundleID, title: window?.title ?? "")
        // Claude, Slack and the like: which chat or channel is open, not just the window's often-same title.
        if let page = PageInfo.front(app) {
            here.page = page.url
            if let title = page.title, !title.isEmpty { here.title = title }
        }
        bounds = window?.bounds

        if here != place {
            place = here
            since = now
            settled = false
            store.place = here
            store.recordSwitch()
            Log.write("at \(here.label)" + (here.page.map { " <\($0)>" } ?? ""))
            // Moved on before the "You seem distracted" countdown ran out: it was about the window you left.
            // (Not the mini block saying which task took over: switching to its window is the point.)
            if checkIn.pending?.auto == true, checkIn.pending?.notice != true { checkIn.close() }
            // Back somewhere that belongs to what you're doing: drop any open question.
            // An answer still in its take-it-back seconds is not an open question: let it finish.
            if checkIn.isShowing, checkIn.pending == nil, store.current?.owns(here) == true { checkIn.close() }
        }
        // The clock runs only in the task's own places. Anywhere else counts once you say it's part of it.
        if !Self.neutral.contains(bundleID) {
            store.setOnTask(store.current?.owns(here) ?? false, at: since)
        }

        if !settled, now.timeIntervalSince(since) >= Prefs.settleSeconds {
            settled = true
            settle(here)
        } else if settled {
            refreshNote(here, now)
        }
    }

    private func settle(_ here: Place) {
        if store.isAsleep { return }
        if Self.neutral.contains(here.bundleID) || here.isIn(store.s.ignoredBundles) { return }
        if store.current?.ignores(here) == true { return }
        if let until = store.snoozed[here.key], until > Date() { return }

        if let current = store.current, current.owns(here) {
            store.touch(here)
            return
        }

        if let owner = store.owner(of: here) {
            let back = FocusTask.backTo(here, among: store.parked)?.id == owner.id
            ask(CheckIn(place: here, current: store.current, resume: owner, suggestion: "", read: nil, autoBack: back))
            return
        }
        // On your Distracted list: the same as the AI saying "break", without waiting for it.
        if store.current != nil, let hit = Distracting.match(here, in: Prefs.distracting) {
            Log.write("on the Distracted list: \(hit)")
            ask(CheckIn(place: here, current: store.current, resume: nil, suggestion: "",
                        read: AIRead(verdict: "break", parked_id: nil, task_name: nil, doing: nil, confidence: 1)))
            return
        }
        if store.current == nil {
            guard Date().timeIntervalSince(lastNoTaskAsk) > Prefs.noTaskAskMinutes * 60 else { return }
            lastNoTaskAsk = Date()
        }
        guard ai.isReady else {
            ask(CheckIn(place: here, current: store.current, resume: nil, suggestion: "", read: nil))
            return
        }

        reading = true
        let current = store.current, parked = store.parked, bounds = bounds
        Task {
            let read = await ai.read(place: here, bounds: bounds, current: current, parked: parked)
            reading = false
            guard place == here else { return }   // moved on while the model was reading
            decide(read, here)
        }
    }

    private func decide(_ read: AIRead?, _ here: Place) {
        guard let read else {
            ask(CheckIn(place: here, current: store.current, resume: nil, suggestion: "", read: nil))
            return
        }
        if read.verdict == "same", read.sure, let current = store.current {
            store.attach(here, to: current.id)
            store.claim(since: since)
            if let doing = read.doing { store.setNote(current.id, doing) }
            Log.write("ai kept \"\(current.name)\" for \(here.label)")
            return
        }
        var resume: FocusTask?
        if read.verdict == "parked", let id = read.parked_id.flatMap(UUID.init(uuidString:)),
           let t = store.task(id), t.status == .parked {
            resume = t
        }
        // Only a new piece of work gets the AI's name; otherwise it tends to repeat a task you already have.
        let name = read.verdict == "new" ? read.task_name?.trimmed ?? "" : ""
        // Sure it's a task you jumped away from: count down to it rather than ask.
        ask(CheckIn(place: here, current: store.current, resume: resume, suggestion: name, read: read,
                    autoBack: resume != nil && read.sure))
    }

    /// Every few minutes on a task, note what is on screen so resuming later shows where you left off.
    private func refreshNote(_ here: Place, _ now: Date) {
        guard !reading, ai.isReady, !store.isAsleep, let current = store.current, current.owns(here),
              now.timeIntervalSince(lastNoteRead) >= Prefs.summaryMinutes * 60 else { return }
        lastNoteRead = now
        reading = true
        let parked = store.parked, bounds = bounds
        Task {
            let read = await ai.read(place: here, bounds: bounds, current: current, parked: parked)
            reading = false
            if read?.verdict == "same", let doing = read?.doing, store.current?.id == current.id {
                store.setNote(current.id, doing)
            }
        }
    }

    private func ask(_ c: CheckIn) {
        // Never swap the question out from under someone who is answering it.
        if checkIn.isShowing, checkIn.busy { return }
        // Went to sleep while the AI was reading.
        if store.isAsleep { return }
        Log.write("ask at \(c.place.label)")
        var c = c
        c.arrivedAt = since
        checkIn.show(c)
    }

    private static func secondsIdle() -> TimeInterval {
        let types: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged]
        return types.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}
