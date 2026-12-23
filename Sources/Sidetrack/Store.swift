import AppKit

/// The single source of truth: tasks, the current one, sessions and jumps. Persisted as JSON.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var s = Snapshot()
    @Published var now = Date()
    /// The last place seen outside Sidetrack itself.
    @Published var place: Place?
    @Published var aiStatus = "Not used yet"
    @Published var aiHealth: AIHealth = .unknown
    @Published private(set) var idle = false
    /// You're in a window the current task owns (or said it's part of it). The clock only runs then.
    private(set) var onTask = true
    /// Seconds at the Mac per day. Kept out of `s` so the per-tick count doesn't redraw or save every time.
    private var activeByDay: [String: Double] = [:]
    /// Places the user called "just a glance", until a time. Not persisted.
    var snoozed: [String: Date] = [:]
    /// Sleep mode: no check-ins and no AI reads until then. Kept across relaunches.
    @Published private(set) var sleepUntil: Date? = UserDefaults.standard.object(forKey: "sleepUntil") as? Date

    private let fileURL = Paths.dataDir.appendingPathComponent("state.json")
    /// Your own tasks, set aside while the tutorial's sample tasks stand in for them (`beginPractice`).
    private var setAside: Snapshot?

    init() {
        load()
        activeByDay = s.active ?? [:]
        rollDayIfNeeded()
        // Pick the clock back up for whatever was current when the app last quit.
        if let id = s.currentID { mutate { $0.openSession(for: id) } }
    }

    // MARK: Reading

    var current: FocusTask? { s.currentID.flatMap(task) }
    var isAsleep: Bool { (sleepUntil ?? .distantPast) > Date() }

    /// Quiet until `length` runs out. The clock still runs in your task's own windows.
    func sleep(_ length: SleepLength) { sleep(until: length.end()) }

    func sleep(until: Date) {
        sleepUntil = until
        UserDefaults.standard.set(until, forKey: "sleepUntil")
        Log.write("sleep until \(until)")
    }

    /// "until 3:40 PM", or "until tomorrow" for the rest of the day.
    var sleepText: String { sleepUntil.map(SleepLength.text(until:)) ?? "" }

    func wake() {
        guard sleepUntil != nil else { return }
        sleepUntil = nil
        UserDefaults.standard.removeObject(forKey: "sleepUntil")
        Log.write("awake")
    }
    func task(_ id: UUID) -> FocusTask? { s.tasks.first { $0.id == id } }

    /// Parked tasks, the one you most recently left first. Items queued for later sit at the bottom.
    /// Dragging in Up next fixes the order (`reorderUpNext`); what you leave after that goes back on top.
    var parked: [FocusTask] {
        s.tasks.filter { $0.status == .parked }.sorted(by: FocusTask.upNextBefore)
    }

    /// Fixes Up next in the order you dragged it to. Any parked task not named keeps its place after them.
    func reorderUpNext(_ ids: [UUID]) {
        let rest = parked.map(\.id).filter { !ids.contains($0) }
        mutate { $0.rankParked(ids + rest) }
    }

    var doneToday: [FocusTask] {
        s.tasks.filter { $0.status == .done && $0.completedAt.map(Calendar.current.isDateInToday) == true }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    func owner(of p: Place) -> FocusTask? {
        if let c = current, c.owns(p) { return c }
        return parked.first { $0.owns(p) }
    }

    // MARK: Today's numbers

    var todaySessions: [Session] {
        let start = Calendar.current.startOfDay(for: now)
        return s.sessions.compactMap { session in
            let end = session.end ?? now
            guard end > start else { return nil }
            return Session(taskID: session.taskID, start: max(session.start, start), end: end)
        }
    }

    func timeToday(_ id: UUID) -> TimeInterval {
        todaySessions.filter { $0.taskID == id }.reduce(0) { $0 + ($1.end ?? now).timeIntervalSince($1.start) }
    }

    var focusToday: TimeInterval {
        todaySessions.reduce(0) { $0 + ($1.end ?? now).timeIntervalSince($1.start) }
    }

    /// The longest run on one task. Pieces split by a short gap (`Prefs.stretchGapMinutes`: a quick look elsewhere,
    /// answering a check-in) join up; leaving for longer, or for another task, ends the run.
    var longestToday: TimeInterval {
        var best: TimeInterval = 0
        var run: (task: UUID, start: Date, end: Date)?
        for session in todaySessions.sorted(by: { $0.start < $1.start }) {
            let end = session.end ?? now
            if let r = run, r.task == session.taskID, session.start.timeIntervalSince(r.end) < Prefs.stretchGapMinutes * 60 {
                run = (r.task, r.start, max(r.end, end))
            } else {
                run = (session.taskID, session.start, end)
            }
            if let r = run { best = max(best, r.end.timeIntervalSince(r.start)) }
        }
        return best
    }

    /// At the Mac but not on a task: other windows, unanswered check-ins, distracted.
    var offTaskToday: TimeInterval { max(0, (activeByDay[now.dayKey] ?? 0) - focusToday) }

    /// Time you marked Distracted today, with the 🌀 or by letting "You seem distracted" run out.
    var distractedToday: TimeInterval { s.distracted?[now.dayKey] ?? 0 }

    func addActive(_ seconds: TimeInterval) {
        activeByDay[Date().dayKey, default: 0] += seconds
    }

    var currentStretch: TimeInterval {
        guard let open = s.sessions.last(where: { $0.end == nil }) else { return 0 }
        return now.timeIntervalSince(open.start)
    }

    var todayJumps: [Jump] { s.jumps.filter { Calendar.current.isDateInToday($0.at) } }

    func describe(_ jump: Jump) -> String {
        let from = jump.from.flatMap(task)?.name
        let to = jump.to.flatMap(task)?.name ?? "a task"
        switch jump.kind {
        case .done:
            return "Finished \(from ?? "a task")"
        case .new:
            if let from { return "Left \(from) for new task \(to)" }
            return "Started \(to)"
        case .resume:
            if let from { return "Left \(from) to go back to \(to)" }
            return "Picked up \(to)"
        }
    }
    var jumpsToday: Int { todayJumps.filter(\.isJump).count }
    var switchesToday: Int { s.switches[now.dayKey] ?? 0 }

    // MARK: Changing things

    func start(_ name: String, at place: Place? = nil, note: String? = nil) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        var t = FocusTask(name: name)
        if let place {
            t.places = [place]
            t.lastPlace = place
        }
        t.note = note
        mutate { snap in
            snap.tasks.append(t)
            snap.makeCurrent(t.id, kind: .new)
        }
        if place != nil { onTask = true }
        Log.write("start \"\(name)\"")
    }

    /// Adds a task to the queue without switching to it. A linked task already here isn't added twice.
    @discardableResult
    func queue(_ name: String, link: TaskLink? = nil) -> FocusTask? {
        let name = name.trimmed
        guard !name.isEmpty else { return nil }
        if let link, linked.contains(link) { return nil }
        var t = FocusTask(name: name)
        t.link = link
        mutate { snap in
            // After a drag, a new task joins the end of the order you set rather than the top.
            let last = snap.tasks.filter { $0.status == .parked }.compactMap(\.queueRank).max()
            t.queueRank = last.map { $0 + 1 }
            snap.tasks.append(t)
        }
        return t
    }

    /// Links of the tasks still open here, so the to-do list doesn't offer them again.
    var linked: Set<TaskLink> {
        Set(s.tasks.filter { $0.status == .parked || $0.status == .active }.compactMap(\.link))
    }

    /// Not today: off Up next and into your to-do app's Inbox. One that came from there just leaves Sidetrack.
    func later(_ id: UUID) {
        guard let t = task(id) else { return }
        if t.link == nil, !practicing { Todoist.shared.addToInbox(t.name) }
        drop(id)
        Log.write("later \"\(t.name)\"")
    }

    func resume(_ id: UUID, bringForward: Bool) {
        mutate { $0.makeCurrent(id, kind: .resume) }
        if bringForward, let p = task(id)?.lastPlace,
           let app = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).first {
            app.activate()
        }
        Log.write("resume \"\(task(id)?.name ?? "")\"")
    }

    func park() {
        mutate { _ = $0.parkCurrent() }
    }

    func complete(_ id: UUID) {
        mutate { snap in
            guard let i = snap.index(of: id) else { return }
            if snap.currentID == id {
                snap.closeSession()
                snap.currentID = nil
            }
            snap.tasks[i].status = .done
            snap.tasks[i].completedAt = Date()
            snap.jumps.append(Jump(at: Date(), from: id, to: nil, kind: .done))
        }
        // Done here is done there: the one thing written to your to-do app without asking.
        if let link = task(id)?.link, link.source == "todoist" { Todoist.shared.close(link.id) }
    }

    /// Finishes the current task and goes back to what you jumped away from (the most recent, or `to`).
    func finishAndReturn(to target: UUID? = nil) {
        guard let current else { return }
        let back = target ?? parked.first?.id
        complete(current.id)
        if let back { resume(back, bringForward: true) }
    }

    func drop(_ id: UUID) {
        mutate { snap in
            guard let i = snap.index(of: id) else { return }
            if snap.currentID == id {
                snap.closeSession()
                snap.currentID = nil
            }
            snap.tasks[i].status = .dropped
            snap.tasks[i].completedAt = Date()
        }
    }

    /// Puts a finished task back on the queue.
    func reopen(_ id: UUID) {
        mutate { snap in
            guard let i = snap.index(of: id) else { return }
            snap.tasks[i].status = .parked
            snap.tasks[i].parkedAt = Date()
            snap.tasks[i].queueRank = nil
            snap.tasks[i].completedAt = nil
        }
        if let link = task(id)?.link, link.source == "todoist" { Todoist.shared.reopen(link.id) }
    }

    /// Distracted, looking back: the time since `t` wasn't really on the task, so it comes off. The clock
    /// doesn't stop; you're past it, and it runs again from now while you're in the task's windows.
    /// The stretch also adds to today's Distracted minutes, from midnight at the earliest and never counted twice.
    func distracted(since t: Date) {
        guard let id = s.currentID else { return }
        let now = Date()
        let at = min(t, now)
        mutate { snap in
            snap.trim(id, after: at)
            let from = max(at, snap.distractedThrough ?? .distantPast, Calendar.current.startOfDay(for: now))
            var days = snap.distracted ?? [:]
            days[now.dayKey, default: 0] += max(0, now.timeIntervalSince(from))
            snap.distracted = days
            snap.distractedThrough = now
        }
        refreshClock()
        Log.write("distracted for the last \(Int(now.timeIntervalSince(at) / 60))m")
    }

    /// Whether you're somewhere the current task owns. `at` is when that changed (you got there, or left).
    /// Called every tick; does nothing when the clock is already right.
    func setOnTask(_ on: Bool, at t: Date = Date()) {
        onTask = on
        refreshClock(at: t)
    }

    /// You said this place is part of the current task: count it from `since` (when you got here),
    /// not from when you answered.
    func claim(since t: Date) {
        onTask = true
        guard let id = s.currentID, !idle else { return }
        mutate { snap in
            if let i = snap.sessions.lastIndex(where: { $0.end == nil }), snap.sessions[i].taskID == id {
                let floor = i > 0 ? (snap.sessions[i - 1].end ?? t) : t
                if snap.sessions[i].start > t { snap.sessions[i].start = max(t, floor) }
            } else {
                snap.openSession(for: id, at: t)
            }
        }
    }

    /// The clock runs only with a task, not away, and in one of its places.
    private func refreshClock(at t: Date = Date()) {
        let run = s.currentID != nil && !idle && onTask
        let open = s.openSession
        if run, open == nil, let id = s.currentID {
            mutate { $0.openSession(for: id, at: t) }
        } else if !run, open != nil {
            mutate { $0.closeSession(at: t) }
        }
    }

    func attach(_ p: Place, to id: UUID, wholeApp: Bool = false) {
        mutate { snap in
            guard let i = snap.index(of: id) else { return }
            if !snap.tasks[i].places.contains(where: { $0.key == p.key }) {
                snap.tasks[i].places.append(p)
                if snap.tasks[i].places.count > 300 { snap.tasks[i].places.removeFirst() }
            }
            if wholeApp, !snap.tasks[i].wholeApps.contains(p.scope) {
                snap.tasks[i].wholeApps.append(p.scope)
            }
            snap.tasks[i].lastPlace = p
        }
    }

    /// Notes that the current task is being worked at `p` right now.
    func touch(_ p: Place) {
        guard let id = s.currentID else { return }
        mutate { snap in
            if let i = snap.index(of: id) { snap.tasks[i].lastPlace = p }
        }
    }

    func setNote(_ id: UUID, _ note: String?) {
        mutate { snap in
            if let i = snap.index(of: id) { snap.tasks[i].note = note?.trimmed }
        }
    }

    func rename(_ id: UUID, _ name: String) {
        let name = name.trimmed
        guard !name.isEmpty else { return }
        mutate { snap in
            if let i = snap.index(of: id) { snap.tasks[i].name = name }
        }
    }

    func removePlace(_ key: String, from id: UUID) {
        mutate { snap in
            if let i = snap.index(of: id) { snap.tasks[i].places.removeAll { $0.key == key } }
        }
    }

    func setWholeApp(_ bundleID: String, _ on: Bool, for id: UUID) {
        mutate { snap in
            guard let i = snap.index(of: id) else { return }
            snap.tasks[i].wholeApps.removeAll { $0 == bundleID }
            if on { snap.tasks[i].wholeApps.append(bundleID) }
        }
    }

    func ignore(_ bundleID: String) {
        mutate { snap in
            if !snap.ignoredBundles.contains(bundleID) { snap.ignoredBundles.append(bundleID) }
        }
    }

    func unignore(_ bundleID: String) {
        mutate { $0.ignoredBundles.removeAll { $0 == bundleID } }
    }

    /// Don't ask about this app while `taskID` is the task. Done or dropped, it no longer applies.
    func ignoreForNow(_ bundleID: String, task taskID: UUID) {
        mutate { snap in
            guard let i = snap.tasks.firstIndex(where: { $0.id == taskID }) else { return }
            var apps = snap.tasks[i].ignoredApps ?? []
            if !apps.contains(bundleID) { apps.append(bundleID) }
            snap.tasks[i].ignoredApps = apps
        }
    }

    func unignoreForNow(_ bundleID: String, task taskID: UUID) {
        mutate { snap in
            guard let i = snap.tasks.firstIndex(where: { $0.id == taskID }) else { return }
            snap.tasks[i].ignoredApps?.removeAll { $0 == bundleID }
        }
    }

    func recordSwitch() {
        mutate { $0.switches[Date().dayKey, default: 0] += 1 }
    }

    /// Stops the clock while nobody is at the keyboard, and starts it again on return.
    func setIdle(_ isIdle: Bool, since: Date = Date()) {
        guard isIdle != idle else { return }
        idle = isIdle
        Log.write(isIdle ? "away" : "back")
        refreshClock(at: since)
    }

    /// At the first tick of a new day, flag everything unfinished as carried over and trim old history.
    func rollDayIfNeeded() {
        let today = Date().dayKey
        guard s.day != today else { return }
        let firstRun = s.day.isEmpty
        mutate { snap in
            snap.day = today
            guard !firstRun else { return }
            let midnight = Calendar.current.startOfDay(for: Date())
            if let i = snap.sessions.lastIndex(where: { $0.end == nil }), snap.sessions[i].start < midnight {
                snap.sessions[i].end = midnight
                snap.sessions.append(Session(taskID: snap.sessions[i].taskID, start: midnight))
            }
            for i in snap.tasks.indices where snap.tasks[i].status == .parked || snap.tasks[i].status == .active {
                snap.tasks[i].carriedOver = true
            }
            let cutoff = Date().addingTimeInterval(-Prefs.historyDays * 86400)
            snap.sessions.removeAll { ($0.end ?? Date()) < cutoff }
            snap.jumps.removeAll { $0.at < cutoff }
            snap.active = snap.active?.filter { $0.key >= cutoff.dayKey }
            snap.distracted = snap.distracted?.filter { $0.key >= cutoff.dayKey }
            snap.tasks.removeAll {
                ($0.status == .done || $0.status == .dropped) && ($0.completedAt ?? $0.createdAt) < cutoff
            }
        }
        activeByDay = activeByDay.filter { $0.key >= Date().addingTimeInterval(-Prefs.historyDays * 86400).dayKey }
        if !firstRun { Log.write("new day \(today)") }
    }

    func heartbeat() { save() }

    /// Called on quit: stop the clock but keep the current task, so it resumes on next launch.
    func quit() { mutate { $0.closeSession() } }

    // MARK: Practice

    /// The tutorial runs the real panel on sample tasks. Your own are set aside with their clock stopped, nothing
    /// is saved meanwhile, and `endPractice` puts them back exactly as they were. A quit mid-tutorial leaves the
    /// file as it was before it started.
    var practicing: Bool { setAside != nil }

    func beginPractice(_ sample: Snapshot) {
        guard setAside == nil else { return }
        mutate { $0.closeSession() }
        setAside = s
        s = sample
        Log.write("practice: sample tasks in")
    }

    func endPractice() {
        guard let own = setAside else { return }
        setAside = nil
        s = own
        if let id = s.currentID { mutate { $0.openSession(for: id) } }
        Log.write("practice: your tasks back")
    }

    // MARK: Persistence

    private func mutate(_ change: (inout Snapshot) -> Void) {
        let hadUpNext = s.tasks.contains { $0.status == .parked }
        change(&s)
        // Up next just ran out: the to-do drawer opens again. The only time it opens or shuts by itself.
        if hadUpNext, !s.tasks.contains(where: { $0.status == .parked }) {
            UserDefaults.standard.set(true, forKey: "todoDrawerOpen")
        }
        save()
    }

    private func save() {
        guard setAside == nil else { return }
        do {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            var snap = s
            snap.active = activeByDay.filter { $0.value > 0 }
            try enc.encode(snap).write(to: fileURL, options: .atomic)
        } catch {
            Log.write("save failed: \(error)")
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        do {
            s = try dec.decode(Snapshot.self, from: data)
            // A session still open means the app did not quit cleanly. End it when the file was last written.
            let lastWrite = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if let i = s.sessions.lastIndex(where: { $0.end == nil }) {
                s.sessions[i].end = max(lastWrite, s.sessions[i].start)
            }
        } catch {
            let backup = Paths.dataDir.appendingPathComponent("state-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
            Log.write("state unreadable, moved to \(backup.lastPathComponent): \(error)")
        }
    }
}
