import Foundation

/// Where you are on screen: an app plus its front window title.
struct Place: Codable, Hashable {
    var bundleID: String
    var appName: String
    var title: String
    /// The page an app like Claude or Slack has open (`PageInfo`), when it can be read. It, not the title, is
    /// what tells their windows apart. Optional so older state files still load, and their places match as before.
    var page: String? = nil

    var key: String { "\(bundleID)|\(page ?? title)" }
    /// The site a page is on ("www.youtube.com"), when there's a page.
    var host: String? { page.flatMap { URLComponents(string: $0)?.host } }

    /// What "counts for this task" and Ignore cover: the site in a browser ("site:youtube.com", any browser),
    /// the app (its bundle ID) everywhere else.
    var scope: String {
        guard PageInfo.browsers.contains(bundleID), let host else { return bundleID }
        return "site:" + (host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
    }
    /// The scope's name: "youtube.com", or the app's.
    var scopeName: String { Place.siteName(scope) ?? appName }
    /// "every youtube.com page", "every Slack window".
    var everyInScope: String { Place.siteName(scope) != nil ? "every \(scopeName) page" : "every \(appName) window" }
    /// Covered by a list of scopes. A browser saved whole before sites existed still covers all its tabs.
    func isIn(_ scopes: [String]) -> Bool { scopes.contains(bundleID) || scopes.contains(scope) }
    /// The site in a "site:" scope, or nil for an app's bundle ID.
    static func siteName(_ scope: String) -> String? { scope.hasPrefix("site:") ? String(scope.dropFirst(5)) : nil }

    /// The same place, or one saved from this app before its pages could be read, under the title it had then.
    func matches(_ p: Place) -> Bool {
        key == p.key || (page == nil && bundleID == p.bundleID && title == p.title)
    }
    var label: String { title.isEmpty ? appName : "\(appName) · \(title)" }

    /// The title says nothing about what's open: empty, or just the app's name ("Claude", "WhatsApp"), which
    /// every window of the app shares. Direction marks some apps put around their name don't count.
    /// A page that could be read says what's open, whatever the title.
    var isGeneric: Bool {
        if page != nil { return false }
        let bare = { (s: String) in
            s.unicodeScalars.filter { !(0x200E...0x200F ~= $0.value || 0x202A...0x202E ~= $0.value || 0x2066...0x2069 ~= $0.value) }
                .map(String.init).joined().trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        let t = bare(title)
        return t.isEmpty || t == bare(appName)
    }
}

enum TaskStatus: String, Codable {
    case active, parked, done, dropped
}

struct FocusTask: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var createdAt = Date()
    var status: TaskStatus = .parked
    /// Every window this task has been worked in. Coming back to one never triggers a check-in.
    var places: [Place] = []
    /// Apps where any window counts as this task.
    var wholeApps: [String] = []
    var parkedAt: Date?
    var completedAt: Date?
    var carriedOver = false
    /// What was on screen last time, written by the AI. Shown as "left off".
    var note: String?
    var lastPlace: Place?
    /// Apps not asked about while this is the task ("Ignore for now"). They go when the task does.
    /// Optional so older state files still load.
    var ignoredApps: [String]?
    /// The same task in your to-do app, when it came from there. Optional so older state files still load.
    var link: TaskLink?
    /// Where you dragged it in Up next. Cleared when the task is parked again, so what you just left goes back on top.
    /// Optional so older state files still load.
    var queueRank: Int?

    /// Up next order: what you just left on top, most recent first, then anything you dragged into place by rank.
    static func upNextBefore(_ a: FocusTask, _ b: FocusTask) -> Bool {
        switch (a.queueRank, b.queueRank) {
        case let (x?, y?): return x < y
        case (nil, _?): return true
        case (_?, nil): return false
        case (nil, nil):
            return (a.parkedAt ?? .distantPast, a.createdAt) > (b.parkedAt ?? .distantPast, b.createdAt)
        }
    }

    func owns(_ p: Place) -> Bool {
        p.isIn(wholeApps) || places.contains { $0.matches(p) }
    }

    func ignores(_ p: Place) -> Bool { p.isIn(ignoredApps ?? []) }

    /// The parked task you are back at, sure enough to switch to without asking: this exact window, with a title
    /// of its own, was worked in for it, and no other parked task claims the window or its app. A whole-app match,
    /// or a window titled only with the app's name, could be any visit to that app, so it still asks.
    static func backTo(_ p: Place, among parked: [FocusTask]) -> FocusTask? {
        guard !p.isGeneric else { return nil }
        let owners = parked.filter { $0.status == .parked && $0.owns(p) }
        guard owners.count == 1, let t = owners.first, t.places.contains(where: { $0.key == p.key }) else { return nil }
        return t
    }
}

/// A task's twin in another app. Only Todoist for now; `source` leaves room for others.
struct TaskLink: Codable, Hashable {
    var source: String
    var id: String

    static func todoist(_ id: String) -> TaskLink { TaskLink(source: "todoist", id: id) }
}

struct Session: Codable, Hashable {
    var taskID: UUID
    var start: Date
    var end: Date?
}

enum JumpKind: String, Codable { case new, resume, done }

struct Jump: Codable, Hashable {
    var at: Date
    var from: UUID?
    var to: UUID?
    var kind: JumpKind

    /// A jump is leaving an unfinished task for another one.
    var isJump: Bool { from != nil && kind != .done }
}

struct Snapshot: Codable {
    var tasks: [FocusTask] = []
    var currentID: UUID?
    var sessions: [Session] = []
    var jumps: [Jump] = []
    /// Window switches per day, keyed by `Date.dayKey`.
    var switches: [String: Int] = [:]
    var ignoredBundles: [String] = []
    var day = ""
    /// Seconds at the Mac (not idle, not locked) per day, keyed by `Date.dayKey`. Optional: older files lack it.
    var active: [String: Double]?
    /// Seconds marked Distracted per day, keyed by `Date.dayKey`. Optional: older files lack it.
    var distracted: [String: Double]?
    /// The end of the last stretch marked Distracted, so marking again over the same time doesn't count it twice.
    var distractedThrough: Date?
}

/// What counts as distracting: the entries in Settings, Distracted. An entry matches an app name, window title or
/// the site a browser tab is on as a whole word, any case, so "X" finds "Home / X" and "x.com" but not "Xcode".
enum Distracting {
    static let defaults = ["X", "Twitter", "Instagram", "TikTok", "Facebook", "Reddit", "YouTube"]

    /// The first entry this place matches, or nil.
    static func match(_ p: Place, in entries: [String]) -> String? {
        let text = "\(p.appName) \(p.title) \(p.host ?? "")"
        return entries.first { entry in
            let e = entry.trimmed
            guard !e.isEmpty else { return false }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: e) + "(?![\\p{L}\\p{N}])"
            return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// One entry per line, as Settings keeps them. Blank lines and repeats drop out.
    static func parse(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw.split(whereSeparator: \.isNewline).map { String($0).trimmed }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

extension Snapshot {
    func index(of id: UUID) -> Int? { tasks.firstIndex { $0.id == id } }

    mutating func closeSession(at t: Date = Date()) {
        guard let i = sessions.lastIndex(where: { $0.end == nil }) else { return }
        sessions[i].end = max(t, sessions[i].start)
    }

    mutating func openSession(for id: UUID, at t: Date = Date()) {
        closeSession(at: t)
        // Never overlap the session before.
        let start = max(t, sessions.last?.end ?? .distantPast)
        sessions.append(Session(taskID: id, start: min(start, Date())))
    }

    var openSession: Session? { sessions.last(where: { $0.end == nil }) }

    /// Takes everything `id` was credited with after `t` back off it.
    mutating func trim(_ id: UUID, after t: Date) {
        sessions.removeAll { $0.taskID == id && $0.start >= t }
        for i in sessions.indices where sessions[i].taskID == id && (sessions[i].end ?? .distantFuture) > t {
            sessions[i].end = t
        }
    }

    @discardableResult
    mutating func parkCurrent() -> UUID? {
        guard let id = currentID else { return nil }
        closeSession()
        if let i = index(of: id) {
            tasks[i].status = .parked
            tasks[i].parkedAt = Date()
            tasks[i].queueRank = nil
        }
        currentID = nil
        return id
    }

    /// Fixes the Up next order to `order`, first to last. Only parked tasks are ranked.
    mutating func rankParked(_ order: [UUID]) {
        var rank = 0
        for id in order {
            guard let i = index(of: id), tasks[i].status == .parked else { continue }
            tasks[i].queueRank = rank
            rank += 1
        }
    }

    mutating func makeCurrent(_ id: UUID, kind: JumpKind) {
        guard currentID != id, index(of: id) != nil else { return }
        let from = parkCurrent()
        guard let i = index(of: id) else { return }
        tasks[i].status = .active
        currentID = id
        openSession(for: id)
        jumps.append(Jump(at: Date(), from: from, to: id, kind: kind))
    }
}

enum Paths {
    static let dataDir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Sidetrack", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
}

extension Date {
    var dayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

extension TimeInterval {
    var hm: String {
        let minutes = Int(self) / 60
        if minutes < 1 { return "\(max(Int(self), 0))s" }
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
