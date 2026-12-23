import AppKit
import ApplicationServices

/// Reads which page an Electron app (Claude, Slack, Notion, Discord) or a web browser (Chrome, Safari, Arc) has open,
/// through Accessibility. Electron windows are often titled with just the app's name, and a browser window's title is
/// whatever its tab says right now; the page's address says which chat, channel, doc or site it is. Needs the
/// Accessibility permission; without it, or with the setting off, places keep their window titles as before.
@MainActor
enum PageInfo {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system's "allow Sidetrack to control this computer" prompt.
    static func request() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Browsers whose front tab is read like an Electron app's page. Chromium ones build their accessibility tree
    /// when asked, the same as Electron; Safari and Firefox keep theirs up anyway.
    nonisolated static let browsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "org.chromium.Chromium", "company.thebrowser.Browser", "company.thebrowser.dia", "com.brave.Browser",
        "com.microsoft.edgemac", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "ai.perplexity.comet",
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox", "app.zen-browser.zen",
    ]

    /// An app whose page can be read: Electron, or a browser.
    static func readable(_ app: NSRunningApplication) -> Bool {
        browsers.contains(app.bundleIdentifier ?? "") || isElectron(app)
    }

    private static var electron: [String: Bool] = [:]
    /// Apps already asked to build their accessibility tree. Electron keeps it up from then on.
    private static var asked: Set<pid_t> = []

    /// Built on Electron: it ships the Electron framework. Checked once per app.
    static func isElectron(_ app: NSRunningApplication) -> Bool {
        guard let id = app.bundleIdentifier, let url = app.bundleURL else { return false }
        if let known = electron[id] { return known }
        let path = url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path
        let yes = FileManager.default.fileExists(atPath: path)
        electron[id] = yes
        return yes
    }

    struct Page: Equatable {
        var url: String?
        var title: String?
    }

    /// The page the front window shows, cleaned, or nil when it can't be read (not Electron or a browser, no
    /// permission, the setting off, or nothing but the app's own frame or a browser's new tab). The first read after asking an app can come back empty
    /// while it builds its tree; the next poll gets it.
    static func front(_ app: NSRunningApplication) -> Page? {
        guard Prefs.readPages, isTrusted, readable(app) else { return nil }
        let name = app.localizedName ?? ""
        for p in pages(pid: app.processIdentifier).pages {
            guard let url = pageURL(p.url) else { continue }
            return Page(url: url, title: cleanTitle(p.title ?? "", appName: name))
        }
        return nil
    }

    /// Every page area in the app's focused window, in tree order, plus what the window itself says.
    /// Electron windows hold a handful of elements, so walking them each poll costs a few milliseconds.
    static func pages(pid: pid_t) -> (window: String?, document: String?, pages: [Page], visited: Int) {
        let app = AXUIElementCreateApplication(pid)
        // A busy or hung app answers late: never hold up the watcher for it.
        AXUIElementSetMessagingTimeout(app, 0.25)
        if asked.insert(pid).inserted {
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        guard let window: AXUIElement = value(app, kAXFocusedWindowAttribute) else { return (nil, nil, [], 0) }
        var found: [Page] = []
        var stack: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0
        while let (e, depth) = stack.popLast(), visited < 5000 {
            visited += 1
            if (value(e, kAXRoleAttribute) as String?) == "AXWebArea" {
                let url: URL? = value(e, "AXURL")
                found.append(Page(url: url?.absoluteString, title: value(e, kAXTitleAttribute)))
                continue   // a page inside a page (an embed) isn't what the window is about
            }
            if depth < 60, let kids: [AXUIElement] = value(e, kAXChildrenAttribute) {
                stack.append(contentsOf: kids.reversed().map { ($0, depth + 1) })
            }
        }
        return (value(window, kAXTitleAttribute), value(window, kAXDocumentAttribute), found, visited)
    }

    /// A web page's address without what changes as you look around it (query, fragment). The app's own frame
    /// (`file://`, `superhuman-app://`) and a blank new chat (`claude.ai/new`) aren't a page you work in: nil.
    nonisolated static func pageURL(_ raw: String?) -> String? {
        guard let raw, let c = URLComponents(string: raw), let scheme = c.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = c.host, !host.isEmpty else { return nil }
        var path = c.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.split(separator: "/").last == "new" { return nil }
        return "\(scheme)://\(host)\(path)"
    }

    /// A page title without the parts every page of the app shares or that change on their own:
    /// "Website fixes - Claude Code" is "Website fixes", "general (Channel) - Acme - 7 new items - Slack" is
    /// "general (Channel) - Acme".
    nonisolated static func cleanTitle(_ raw: String, appName: String) -> String {
        let bare = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let app = bare(appName)
        let kept = raw.components(separatedBy: " - ").filter { part in
            let p = bare(part)
            if p.isEmpty || p == app || p == "claude code" { return false }
            return p.range(of: #"^\d+ new (items?|messages?)$"#, options: .regularExpression) == nil
        }
        return WindowInfo.normalize(kept.joined(separator: " - "))
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    }

    private static func value<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
        if T.self == AXUIElement.self, let v, CFGetTypeID(v) == AXUIElementGetTypeID() { return (v as! T) }
        return v as? T
    }

    /// `…probe.page`: logs every page each running Electron app and browser shows, what Sidetrack would use, and the time.
    static func probe() {
        guard isTrusted else {
            Log.write("page probe: Accessibility is off, asking")
            return request()
        }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && readable($0) }
        if apps.isEmpty { Log.write("page probe: no Electron apps or browsers running") }
        for app in apps {
            let name = app.localizedName ?? app.bundleIdentifier ?? "?"
            let start = Date()
            let r = pages(pid: app.processIdentifier)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            Log.write("page probe: \(name) window \"\(r.window ?? "-")\" · \(r.pages.count) page(s), \(r.visited) elements, \(ms)ms")
            for p in r.pages { Log.write("page probe:   \(p.url ?? "no url") · \"\(p.title ?? "-")\"") }
            if let used = front(app) { Log.write("page probe:   uses \(used.url ?? "-") · \"\(used.title ?? "")\"") }
        }
    }
}
