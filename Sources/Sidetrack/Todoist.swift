import AppKit
import AuthenticationServices
import CryptoKit

/// A task in Todoist, as the to-do drawer lists it.
struct TodoItem: Identifiable, Hashable {
    let id: String
    let name: String
    /// Project name, "overdue", or empty.
    let detail: String
    let overdue: Bool
}

/// Todoist as the long list behind Up next. Reads today's tasks and the Inbox when the panel opens; writes only
/// two things: closing a task you finished here, and adding one you sent there with Later.
/// Connected by "Sign in with Todoist" (OAuth, PKCE, no client secret) or a pasted personal API token. Tokens live
/// in the login Keychain (accounts `todoist-token` and, for sign-in, `todoist-refresh`), never in a file.
@MainActor
final class Todoist: NSObject, ObservableObject {
    static let shared = Todoist()
    static let account = "todoist-token"
    static let refreshAccount = "todoist-refresh"
    static let tokenPage = URL(string: "https://app.todoist.com/app/settings/integrations/developer")!
    private static let base = "https://api.todoist.com/api/v1"
    /// Todoist's "Client ID Metadata Document": the client is this URL, served by `server/oauth/todoist.json`.
    private static let clientID = httpsConfiguration("SidetrackTodoistClientID")
    /// Todoist only sends you back to HTTPS; `server/api/todoist-callback.js` bounces it to sidetrack://todoist.
    private static let redirect = httpsConfiguration("SidetrackTodoistRedirectURI")
    static var canSignIn: Bool { !clientID.isEmpty && !redirect.isEmpty }

    private static func httpsConfiguration(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              let url = URL(string: value), url.scheme == "https", url.host != nil else { return "" }
        return value
    }
    private static let tokenURL = URL(string: "https://api.todoist.com/oauth/access_token")!
    /// Opening the panel again within this long shows what was fetched last time.
    private static let freshFor: TimeInterval = 180

    @Published private(set) var today: [TodoItem] = []
    @Published private(set) var inbox: [TodoItem] = []
    /// Why the lists can't be fetched, for Settings. Nil once a fetch works.
    @Published private(set) var problem: String?
    @Published private(set) var fetchedAt: Date?
    /// The Todoist sign-in window is up.
    @Published private(set) var signingIn = false

    private var fetching = false
    private var inboxID: String?
    private var projects: [String: String] = [:]
    /// Read from the Keychain once, then kept in memory.
    private var cachedToken: String??

    private var session: ASWebAuthenticationSession?

    private var token: String? {
        if let cachedToken { return cachedToken }
        let t = Keychain.read(Self.account)
        cachedToken = .some(t)
        return t
    }

    /// Sign-in tokens last an hour; this is when the current one runs out. Nil for a pasted token, which doesn't.
    private var expiry: Date? {
        get { (UserDefaults.standard.object(forKey: "todoistExpiry") as? Double).map(Date.init(timeIntervalSince1970:)) }
        set { UserDefaults.standard.set(newValue?.timeIntervalSince1970, forKey: "todoistExpiry") }
    }

    var hasToken: Bool { token != nil }
    /// The drawer and Later show only when this is true.
    var connected: Bool { Prefs.todoistEnabled && hasToken }
    /// The tutorial's made-up to-dos. While set, the drawer and Later show (connected or not) on these, and
    /// nothing is sent to Todoist.
    @Published var sample: [TodoItem]?
    /// The drawer and Later are offered: connected, or the tutorial is running.
    var offered: Bool { connected || sample != nil }

    /// A personal API token pasted in Settings. Empty disconnects.
    func saveToken(_ value: String) {
        store(access: value.trimmed, renewal: nil, expiresIn: nil)
    }

    func disconnect() {
        if Self.canSignIn, let token, Keychain.read(Self.refreshAccount) != nil {
            // Best effort: tell Todoist the sign-in is over. Nothing depends on the answer.
            var req = URLRequest(url: URL(string: Self.base + "/revoke")!, timeoutInterval: 10)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.form(["token": token, "client_id": Self.clientID])
            Task { _ = try? await URLSession.shared.data(for: req) }
        }
        store(access: "", renewal: nil, expiresIn: nil)
        Log.write("todoist disconnected")
    }

    private func store(access: String, renewal: String?, expiresIn: Double?) {
        if access.isEmpty { Keychain.delete(Self.account) } else { Keychain.write(access, account: Self.account) }
        if let renewal { Keychain.write(renewal, account: Self.refreshAccount) } else { Keychain.delete(Self.refreshAccount) }
        expiry = renewal == nil ? nil : expiresIn.map { Date().addingTimeInterval($0) }
        cachedToken = nil
        inboxID = nil
        projects = [:]
        today = []
        inbox = []
        problem = nil
        fetchedAt = nil
        refresh(force: true)
    }

    // MARK: Sign in with Todoist

    /// Opens Todoist's own sign-in and consent page. On the way back the app trades the code for tokens itself,
    /// proving it started the sign-in with PKCE, so no secret is needed anywhere.
    func signIn() {
        guard !signingIn else { return }
        guard Self.canSignIn else {
            problem = "OAuth sign-in is not configured for this build. Use a personal API token instead."
            return
        }
        let verifier = Self.randomURLSafe(64)
        let state = Self.randomURLSafe(24)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var url = URLComponents(string: "https://app.todoist.com/oauth/authorize")!
        url.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "scope", value: "data:read_write"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: Self.redirect),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
        ]
        signingIn = true
        problem = nil
        let session = ASWebAuthenticationSession(url: url.url!, callback: .customScheme("sidetrack")) { [weak self] callback, error in
            Task { @MainActor in self?.signedIn(callback, error, state: state, verifier: verifier) }
        }
        session.presentationContextProvider = self
        // Reuse a Todoist login already in Safari, so most people only see the "Allow" page.
        session.prefersEphemeralWebBrowserSession = false
        self.session = session
        if !session.start() {
            signingIn = false
            problem = "Couldn't open Todoist's sign-in."
        }
        Log.write("todoist sign-in started")
    }

    private func signedIn(_ callback: URL?, _ error: Error?, state: String, verifier: String) {
        session = nil
        if let error {
            signingIn = false
            if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { problem = "Sign-in didn't finish. Try again." }
            Log.write("todoist sign-in ended: \(error.localizedDescription)")
            return
        }
        let items = URLComponents(url: callback ?? URL(string: "sidetrack://todoist")!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state, let code = value("code") else {
            signingIn = false
            problem = value("error") == "access_denied" ? "Todoist wasn't allowed. Sign in again to connect it." : "Sign-in didn't finish. Try again."
            Log.write("todoist sign-in refused: \(value("error") ?? "state mismatch")")
            return
        }
        Task {
            do {
                let reply = try await tokenCall(["client_id": Self.clientID, "grant_type": "authorization_code", "code": code,
                                                 "redirect_uri": Self.redirect, "code_verifier": verifier])
                store(access: reply.access_token, renewal: reply.refresh_token, expiresIn: reply.expires_in)
                Log.write("todoist signed in")
            } catch {
                problem = "Todoist didn't finish the sign-in. Try again."
                Log.write("todoist token exchange failed: \(error)")
            }
            signingIn = false
        }
    }

    /// A fresh access token from the refresh token. Todoist rotates the refresh token each time.
    private func renew() async throws -> String {
        guard Self.canSignIn, let refresh = Keychain.read(Self.refreshAccount) else { throw TodoistError.badToken }
        let reply = try await tokenCall(["client_id": Self.clientID, "grant_type": "refresh_token", "refresh_token": refresh])
        Keychain.write(reply.access_token, account: Self.account)
        if let next = reply.refresh_token { Keychain.write(next, account: Self.refreshAccount) }
        expiry = reply.expires_in.map { Date().addingTimeInterval($0) }
        cachedToken = .some(reply.access_token)
        Log.write("todoist token renewed")
        return reply.access_token
    }

    private func tokenCall(_ fields: [String: String]) async throws -> TokenReply {
        var req = URLRequest(url: Self.tokenURL, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.form(fields)
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 || code == 401 { throw TodoistError.badToken }
        guard (200..<300).contains(code) else { throw TodoistError.http(code) }
        return try JSONDecoder().decode(TokenReply.self, from: data)
    }

    /// A token good for the next request: renewed first when a sign-in token is about to run out.
    private func liveToken() async throws -> String {
        guard let token else { throw TodoistError.noToken }
        if let expiry, Date() > expiry.addingTimeInterval(-60) { return try await renew() }
        return token
    }

    /// Sends one API request, renewing a sign-in token once if Todoist says it has expired.
    private func call(_ build: (String) -> URLRequest) async throws -> (Data, Int) {
        var (data, response) = try await URLSession.shared.data(for: build(try await liveToken()))
        var code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401, Keychain.read(Self.refreshAccount) != nil {
            (data, response) = try await URLSession.shared.data(for: build(try await renew()))
            code = (response as? HTTPURLResponse)?.statusCode ?? 0
        }
        if code == 401 || code == 403 { throw TodoistError.badToken }
        return (data, code)
    }

    private static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").utf8)
    }

    private static func randomURLSafe(_ bytes: Int) -> String {
        var raw = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &raw)
        return Data(raw).base64URL
    }

    // MARK: Reading

    /// Called when the panel opens. Does nothing if the last fetch is recent.
    func refresh(force: Bool = false) {
        guard connected, sample == nil else { return }
        if !force, let at = fetchedAt, Date().timeIntervalSince(at) < Self.freshFor { return }
        guard !fetching else { return }
        fetching = true
        Task {
            await load()
            fetching = false
        }
    }

    private func load() async {
        do {
            if inboxID == nil {
                let list: [APIProject] = try await get("/projects", ["limit": "200"])
                projects = Dictionary(list.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
                inboxID = list.first { $0.inbox_project == true }?.id
            }
            let due: [APITask] = try await get("/tasks/filter", ["query": "today | overdue", "limit": "50"])
            let todayKey = Date().dayKey
            today = due
                .map { t -> (TodoItem, Int) in
                    let day = String((t.due?.date ?? todayKey).prefix(10))
                    let late = day < todayKey
                    let project = t.project_id == inboxID ? "" : projects[t.project_id] ?? ""
                    return (TodoItem(id: t.id, name: Self.plain(t.content), detail: late ? "overdue" : project, overdue: late),
                            t.day_order ?? t.child_order ?? 0)
                }
                .sorted { ($0.0.overdue ? 0 : 1, $0.1) < ($1.0.overdue ? 0 : 1, $1.1) }
                .map(\.0)
            if let inboxID {
                let tasks: [APITask] = try await get("/tasks", ["project_id": inboxID, "limit": "50"])
                inbox = tasks.filter { $0.parent_id == nil }
                    .sorted { ($0.child_order ?? 0) < ($1.child_order ?? 0) }
                    .map { TodoItem(id: $0.id, name: Self.plain($0.content), detail: "", overdue: false) }
            }
            problem = nil
            fetchedAt = Date()
            Log.write("todoist: \(today.count) today, \(inbox.count) in inbox")
        } catch {
            problem = (error as? TodoistError)?.text ?? "Couldn't reach Todoist."
            Log.write("todoist fetch failed: \(error)")
        }
    }

    /// Todoist task names can hold Markdown links: keep the words, drop the URL.
    nonisolated static func plain(_ content: String) -> String {
        content.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression).trimmed
    }

    // MARK: Writing

    /// Done here, so done there. Recurring tasks move to their next date, as in Todoist.
    func close(_ id: String) {
        today.removeAll { $0.id == id }
        inbox.removeAll { $0.id == id }
        send("/tasks/\(id)/close", what: "close")
    }

    func reopen(_ id: String) {
        send("/tasks/\(id)/reopen", what: "reopen")
    }

    /// Later: a task that didn't come from Todoist goes to your Inbox there.
    func addToInbox(_ name: String) {
        send("/tasks", body: ["content": name], what: "add to inbox")
    }

    private func send(_ path: String, body: [String: String]? = nil, what: String) {
        guard connected, sample == nil else { return }
        Task {
            do {
                let (_, code) = try await call { token in
                    var req = URLRequest(url: URL(string: Self.base + path)!, timeoutInterval: 15)
                    req.httpMethod = "POST"
                    req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                    if let body {
                        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        req.httpBody = try? JSONEncoder().encode(body)
                    }
                    return req
                }
                Log.write("todoist \(what): \(code)")
            } catch {
                Log.write("todoist \(what) failed: \(error.localizedDescription)")
            }
            // Fetch again so the lists match Todoist (a Later shows up in Inbox). The old lists stay up meanwhile;
            // clearing fetchedAt here would hide the drawer.
            refresh(force: true)
        }
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> [T] {
        var parts = URLComponents(string: Self.base + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, code) = try await call { token in
            var req = URLRequest(url: parts.url!, timeoutInterval: 15)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            return req
        }
        guard (200..<300).contains(code) else { throw TodoistError.http(code) }
        return try JSONDecoder().decode(Page<T>.self, from: data).results
    }
}

private enum TodoistError: Error {
    case noToken, badToken, http(Int)

    var text: String {
        switch self {
        case .noToken: return "No Todoist token yet."
        case .badToken: return "Todoist didn't accept the connection. Sign in again."
        case .http(let code): return "Todoist answered \(code). Try again in a bit."
        }
    }
}

extension Todoist: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? ASPresentationAnchor() }
    }
}

extension Data {
    /// Base64 with the URL-safe alphabet and no padding, as PKCE wants.
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private struct TokenReply: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Double?
}

private struct Page<T: Decodable>: Decodable {
    let results: [T]
}

private struct APIProject: Decodable {
    let id: String
    let name: String
    let inbox_project: Bool?
}

private struct APITask: Decodable {
    struct Due: Decodable { let date: String }
    let id: String
    let content: String
    let project_id: String
    let parent_id: String?
    let child_order: Int?
    let day_order: Int?
    let due: Due?
}
