import AppKit
import ScreenCaptureKit
import SwiftUI

/// User settings. SwiftUI views read and write the same keys through @AppStorage.
enum Prefs {
    static let defaultModel = "anthropic/claude-haiku-5.5"
    private static var d: UserDefaults { .standard }

    static var settleSeconds: Double { d.object(forKey: "settleSeconds") as? Double ?? 20 }
    static var idleMinutes: Double { d.object(forKey: "idleMinutes") as? Double ?? 5 }
    static var summaryMinutes: Double { d.object(forKey: "summaryMinutes") as? Double ?? 5 }
    static var aiEnabled: Bool { d.object(forKey: "aiEnabled") as? Bool ?? true }
    static var model: String {
        let m = d.string(forKey: "model")?.trimmed ?? ""
        return m.isEmpty ? defaultModel : m
    }
    static var onboarded: Bool {
        get { d.bool(forKey: "onboarded") }
        set { d.set(newValue, forKey: "onboarded") }
    }

    /// The system-wide shortcut, or nil when it's turned off.
    static var shortcut: Shortcut? {
        get {
            if d.bool(forKey: "hotKeyOff") { return nil }
            guard let label = d.string(forKey: "hotKeyLabel") else { return .standard }
            return Shortcut(keyCode: d.integer(forKey: "hotKeyCode"), modifiers: d.integer(forKey: "hotKeyMods"), label: label)
        }
        set {
            d.set(newValue == nil, forKey: "hotKeyOff")
            if let s = newValue {
                d.set(s.keyCode, forKey: "hotKeyCode")
                d.set(s.modifiers, forKey: "hotKeyMods")
                d.set(s.label, forKey: "hotKeyLabel")
            }
        }
    }

    /// Voice mode: what you say to a check-in is read as an answer and locks in after a short pause.
    static var voiceMode: Bool { d.bool(forKey: "voiceMode") }
    /// Start listening as soon as a check-in pops up, not only when you ask.
    static var voiceAutoListen: Bool { d.bool(forKey: "voiceAutoListen") }
    static var lockInSeconds: Double { d.object(forKey: "lockInSeconds") as? Double ?? 3 }
    /// Letting go of the held mic acts on what you said right away, instead of only filling the field.
    static var holdToTalkSubmits: Bool { d.object(forKey: "holdToTalkSubmits") as? Bool ?? true }
    /// After letting go, this long to take back what you said (esc) before it counts. 0: it counts at once.
    static var undoSeconds: Double { d.object(forKey: "undoSeconds") as? Double ?? 5 }
    /// How long the mic has to be held before it listens. Shorter than that is a click: type instead.
    static var holdDelay: Double { d.object(forKey: "holdDelay") as? Double ?? 0.25 }
    /// In voice mode, this much silence ends what you're saying.
    static var voicePauseSeconds: Double { d.object(forKey: "voicePauseSeconds") as? Double ?? 1.4 }

    // Check-ins
    /// "Just a glance" stops asking about that window for this long.
    static var glanceMinutes: Double { d.object(forKey: "glanceMinutes") as? Double ?? 15 }
    /// Distracted stops asking about that window for this long. The key is from when it was called Sidetracked.
    static var distractedQuietMinutes: Double { d.object(forKey: "sidetrackMinutes") as? Double ?? 30 }
    /// With no task, ask what you're on at most this often.
    static var noTaskAskMinutes: Double { d.object(forKey: "noTaskAskMinutes") as? Double ?? 10 }
    /// How sure the AI has to be that it's the same task to skip asking (0 to 1).
    static var aiSureThreshold: Double { d.object(forKey: "aiSureThreshold") as? Double ?? 0.75 }
    /// A panel you opened yourself closes when you click in another app.
    static var closeOnClickAway: Bool { d.object(forKey: "closeOnClickAway") as? Bool ?? true }
    /// When the AI sees something distracting, mark Distracted after this many seconds unless you press esc.
    /// 0: only say so. The key is from when it was called Sidetracked.
    static var autoDistractedSeconds: Double { d.object(forKey: "autoSidetrackSeconds") as? Double ?? 5 }
    /// Apps and sites that count as distracting, one per line (`Distracting`). Unset: the defaults.
    static var distractingRaw: String { d.string(forKey: "distracting") ?? Distracting.defaults.joined(separator: "\n") }
    static var distracting: [String] { Distracting.parse(distractingRaw) }
    /// Back in a window of a task you jumped away from: switch to it after this many seconds unless you press esc.
    /// 0: always ask.
    static var autoResumeSeconds: Double { d.object(forKey: "autoResumeSeconds") as? Double ?? 5 }
    /// In apps like Claude and Slack, tell windows apart by the page they show (`PageInfo`). Needs Accessibility.
    static var readPages: Bool { d.object(forKey: "readPages") as? Bool ?? true }
    /// How long the sleep button quiets Sidetrack when you just click it.
    static var sleepDefault: SleepLength { SleepLength(rawValue: d.string(forKey: "sleepDefault") ?? "") ?? .halfHour }

    // Tracking
    /// Pieces of one task split by less than this still count as one stretch for "longest".
    static var stretchGapMinutes: Double { d.object(forKey: "stretchGapMinutes") as? Double ?? 2 }
    /// Finished tasks and history older than this are trimmed at the start of a day.
    static var historyDays: Double { d.object(forKey: "historyDays") as? Double ?? 30 }
    /// The menu bar shows the time on the current task next to the icon.
    static var menuBarTime: Bool { d.object(forKey: "menuBarTime") as? Bool ?? true }
    /// The task's name beside the icon, cut to `menuBarTaskChars`.
    static var menuBarTask: Bool { d.object(forKey: "menuBarTask") as? Bool ?? false }
    static var menuBarTaskChars: Int { d.object(forKey: "menuBarTaskChars") as? Int ?? 16 }
    /// "+2" beside the icon while you have things you jumped from.
    static var menuBarJumped: Bool { d.object(forKey: "menuBarJumped") as? Bool ?? false }

    /// Show your Todoist list in the panel, close tasks there when they're done here, and offer Later.
    static var todoistEnabled: Bool { d.object(forKey: "todoistEnabled") as? Bool ?? true }

    static var provider: AIProvider { AIProvider(rawValue: d.string(forKey: "provider") ?? "") ?? .openRouter }
    /// Endpoint of Sidetrack's own server, once it exists.
    static var serverURL: String { d.string(forKey: "serverURL")?.trimmed ?? "" }

    /// Secrets read from the Keychain once, then kept in memory. The watcher asks every tick.
    private static var cache: [String: String?] = [:]

    /// The credential for the chosen provider: an OpenRouter key, or a Sidetrack account token.
    static var secret: String? { secret(for: provider) }

    static func secret(for provider: AIProvider) -> String? {
        let account = provider.keychainAccount
        if let cached = cache[account] { return cached }
        var value = Keychain.read(account)
        if value == nil, provider == .openRouter {
            value = migrateKeyFile()
            if value == nil, let env = ProcessInfo.processInfo.environment["OPENROUTER_API_KEY"], !env.isEmpty { value = env }
        }
        cache[account] = value
        return value
    }

    static func saveSecret(_ value: String, for provider: AIProvider) {
        let v = value.trimmed
        if v.isEmpty { Keychain.delete(provider.keychainAccount) } else { Keychain.write(v, account: provider.keychainAccount) }
        cache[provider.keychainAccount] = nil
    }

    /// Version 0.1 kept the OpenRouter key in a plain file. Move it into the Keychain and delete the file.
    private static func migrateKeyFile() -> String? {
        let url = Paths.dataDir.appendingPathComponent("openrouter.key")
        guard let key = try? String(contentsOf: url, encoding: .utf8).trimmed, !key.isEmpty else { return nil }
        guard Keychain.write(key, account: AIProvider.openRouter.keychainAccount) else { return key }
        try? FileManager.default.removeItem(at: url)
        Log.write("moved OpenRouter key from file to Keychain")
        return key
    }
}

/// Where AI reads go. Same screenshot, prompt and verdict either way; only the endpoint and credential differ.
enum AIProvider: String, CaseIterable, Identifiable {
    /// Bring your own key: the app calls OpenRouter directly.
    case openRouter
    /// Sidetrack's own server, which holds the OpenRouter key, meters usage and bills. Not live yet.
    case sidetrack

    var id: String { rawValue }
    var label: String { self == .openRouter ? "OpenRouter, your own key" : "Sidetrack account" }
    var keychainAccount: String { self == .openRouter ? "openrouter-api-key" : "sidetrack-token" }
}

/// How long sleep mode lasts: no check-ins and no AI reads until then.
enum SleepLength: String, CaseIterable, Identifiable {
    case halfHour, hour, twoHours, today

    var id: String { rawValue }
    var label: String {
        switch self {
        case .halfHour: return "30 minutes"
        case .hour: return "1 hour"
        case .twoHours: return "2 hours"
        case .today: return "The rest of today"
        }
    }

    /// "until 3:40 PM", or "until tomorrow" for the rest of the day.
    static func text(until: Date) -> String {
        if !Calendar.current.isDate(until, inSameDayAs: Date()) { return "until tomorrow" }
        return "until \(until.formatted(date: .omitted, time: .shortened))"
    }

    func end(from now: Date = Date()) -> Date {
        switch self {
        case .halfHour: return now.addingTimeInterval(30 * 60)
        case .hour: return now.addingTimeInterval(60 * 60)
        case .twoHours: return now.addingTimeInterval(2 * 60 * 60)
        case .today:
            let cal = Calendar.current
            return cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(8 * 60 * 60)
        }
    }
}

/// Generic passwords in the login Keychain, under Sidetrack's bundle ID.
enum Keychain {
    private static let service = "com.theopenstudio.sidetrack"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func write(_ value: String, account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(q as CFDictionary, nil)
        if status != errSecSuccess { Log.write("keychain write failed: \(status)") }
        return status == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// Local debug log in the data folder. It contains window titles, so it never leaves the Mac.
enum Log {
    private static let url = Paths.dataDir.appendingPathComponent("sidetrack.log")
    private static let queue = DispatchQueue(label: "sidetrack.log")

    static func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        queue.async {
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }

    /// The last part of the log, for a feedback report the person chose to include it in.
    static func tail(maxBytes: Int = 30_000) -> String {
        guard let data = try? Data(contentsOf: url) else { return "" }
        return String(decoding: data.suffix(maxBytes), as: UTF8.self)
    }

    /// Keeps the log from growing without bound.
    static func trim() {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > 2_000_000 { try? FileManager.default.removeItem(at: url) }
    }
}

/// Reads the front window of an app. Titles need Screen Recording permission; without it they come back empty.
enum WindowInfo {
    static func front(pid: pid_t) -> (title: String, bounds: CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        var fallback: (String, CGRect)?
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? pid_t) == pid,
                  (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
            var rect = CGRect.zero
            if let b = w[kCGWindowBounds as String] {
                rect = CGRect(dictionaryRepresentation: b as! CFDictionary) ?? .zero
            }
            guard rect.height > 60, rect.width > 60 else { continue }
            let name = normalize(w[kCGWindowName as String] as? String ?? "")
            if !name.isEmpty { return (name, rect) }
            if fallback == nil { fallback = ("", rect) }
        }
        return fallback
    }

    /// Strips the parts of a title that change without the work changing: unread counts, edited markers.
    static func normalize(_ title: String) -> String {
        var t = title.trimmed
        t = t.replacingOccurrences(of: #"^\(\d+\)\s*"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s*[—–-]\s*(Edited|Modified)$"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "●", with: "").replacingOccurrences(of: "•", with: "").trimmed
        return t.count > 140 ? String(t.prefix(140)) : t
    }
}

enum Capture {
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }
    static func request() { _ = CGRequestScreenCaptureAccess() }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    enum Failure: LocalizedError {
        case noDisplay, encode
        var errorDescription: String? {
            switch self {
            case .noDisplay: return "No display to capture"
            case .encode: return "Could not encode the screenshot"
            }
        }
    }

    /// A JPEG of the display holding `rect` (the front window), with Sidetrack's own windows left out.
    static func screenshotJPEG(near rect: CGRect?) async throws -> Data {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var display = content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays.first
        if let rect {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            if let d = content.displays.first(where: { $0.frame.contains(center) }) { display = d }
        }
        guard let display else { throw Failure.noDisplay }
        let mine = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let width = 1440
        config.width = width
        config.height = Int(Double(display.height) * Double(width) / Double(max(display.width, 1)))
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.6])
        else { throw Failure.encode }
        return data
    }
    /// A PNG of one area of the main display, Sidetrack included. For checking how the panel looks.
    static func snapshotPNG(of rect: NSRect, to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { throw Failure.noDisplay }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let config = SCStreamConfiguration()
        // Only the part on screen: asking past an edge fails.
        let rect = rect.intersection(CGRect(x: 0, y: 0, width: CGFloat(display.width), height: CGFloat(display.height)))
        guard !rect.isEmpty else { throw Failure.noDisplay }
        // Cocoa's origin is bottom left; the display's is top left.
        config.sourceRect = CGRect(x: rect.minX, y: CGFloat(display.height) - rect.maxY, width: rect.width, height: rect.height)
        config.width = Int(rect.width * 2)
        config.height = Int(rect.height * 2)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.encode }
        try data.write(to: url)
    }
}

/// Stable color per task, for the timeline.
enum TaskColor {
    private static let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .yellow, .red, .indigo, .mint]
    static func of(_ id: UUID) -> Color { palette[Int(id.uuid.0) % palette.count] }
}

/// An app's icon, or a globe for a site scope ("site:youtube.com").
struct AppIcon: View {
    let bundleID: String
    var body: some View {
        if Place.siteName(bundleID) != nil {
            Image(systemName: "globe").resizable().foregroundStyle(.secondary)
        } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
        } else {
            Image(systemName: "app").resizable().foregroundStyle(.secondary)
        }
    }
}

/// Dashboard and settings are plain AppKit windows, which behave predictably in a menu bar app.
@MainActor
enum Windows {
    private static var dashboard: NSWindow?
    private static var settings: NSWindow?

    static func showDashboard() {
        show(&dashboard, title: "Sidetrack", size: NSSize(width: 820, height: 700), view: DashboardView(store: .shared))
    }

    static var settingsFrame: NSRect? { settings?.frame }
    static var settingsOpen: Bool { settings?.isVisible ?? false }
    static func closeSettings() { settings?.close() }

    /// Opens Settings, on `page` when given (the window is reused, so it jumps there).
    static func showSettings(page: SettingsPage? = nil) {
        if let page { SettingsRouter.shared.page = page }
        show(&settings, title: "Sidetrack Settings", size: NSSize(width: 820, height: 680), view: SettingsView(store: .shared))
    }

    private static func show<V: View>(_ window: inout NSWindow?, title: String, size: NSSize, view: V) {
        StatusBar.shared?.hide()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = title
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: view)
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
