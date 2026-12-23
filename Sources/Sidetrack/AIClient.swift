import AppKit

/// What the model makes of a screenshot.
struct AIRead: Decodable {
    var verdict: String          // same | parked | new | break
    var parked_id: String?
    var task_name: String?
    var doing: String?
    var confidence: Double?

    var sure: Bool { (confidence ?? 0) >= Prefs.aiSureThreshold }
}

/// Whether AI reads can actually happen right now. Shown in the menu so a dead connection is never silent.
enum AIHealth: Equatable {
    case unknown
    case checking
    case ok(String)
    case problem(String)

    var text: String {
        switch self {
        case .unknown: return "AI: not checked yet"
        case .checking: return "AI: checking…"
        case .ok(let detail): return "AI working · \(detail)"
        case .problem(let why): return "AI not working: \(why)"
        }
    }

    /// The one-line version for the menu. Credits and key balances stay in `text` (tooltip, Settings).
    var short: String {
        switch self {
        case .unknown: return "AI not checked"
        case .checking: return "AI checking…"
        case .ok: return "AI connected"
        case .problem: return "AI not working"
        }
    }
}

/// Sends a screenshot plus task context to the chosen provider and reads back a verdict.
/// Both providers speak the OpenAI-compatible chat format; Sidetrack's server is a metered proxy to OpenRouter.
@MainActor
final class AIClient {
    static let shared = AIClient()

    var isReady: Bool { featureAvailable(.aiReads) && Prefs.aiEnabled && Capture.hasPermission && Self.route() != nil }

    private static func route() -> (url: URL, secret: String)? {
        guard let secret = Prefs.secret else { return nil }
        switch Prefs.provider {
        case .openRouter:
            return (URL(string: "https://openrouter.ai/api/v1/chat/completions")!, secret)
        case .sidetrack:
            guard let url = URL(string: Prefs.serverURL),
                  url.scheme == "https" || url.host == "localhost" else { return nil }
            return (url, secret)
        }
    }

    /// Asks the provider whether reads will go through: key valid, key limit not hit, account has credits.
    func checkHealth() async {
        let store = Store.shared
        guard Prefs.aiEnabled else { return set(.problem("AI check-ins are turned off")) }
        guard Capture.hasPermission else { return set(.problem("Screen Recording is off")) }
        switch Prefs.provider {
        case .sidetrack:
            set(Self.route() == nil ? .problem("Sidetrack's server isn't live yet") : .ok("server configured"))
        case .openRouter:
            guard let key = Prefs.secret else { return set(.problem("no OpenRouter key saved")) }
            if store.aiHealth == .unknown { store.aiHealth = .checking }
            do {
                let info: KeyInfo = try await get("https://openrouter.ai/api/v1/key", key: key)
                // The credits endpoint can refuse ordinary keys; treat that as "balance unknown".
                let credits: Credits? = try? await get("https://openrouter.ai/api/v1/credits", key: key)
                let balance = credits.map { $0.data.total_credits - $0.data.total_usage }
                Log.write("health: key usage \(info.data.usage ?? 0), limit \(info.data.limit.map { "\($0)" } ?? "none"), remaining \(info.data.limit_remaining.map { "\($0)" } ?? "n/a"), account balance \(balance.map { "\($0)" } ?? "unknown")")

                if let remaining = info.data.limit_remaining, remaining <= 0.001 {
                    set(.problem("this key hit its \(money(info.data.limit ?? 0)) spending limit. Raise it at openrouter.ai/settings/keys"))
                } else if let balance, balance <= 0.001 {
                    let cap = info.data.limit.map { " The key's \(money($0)) limit only caps spending." } ?? ""
                    set(.problem("your OpenRouter account has \(money(max(balance, 0))) in credits.\(cap) Add credits at openrouter.ai/settings/credits"))
                } else {
                    var parts: [String] = []
                    if let balance { parts.append("\(money(balance)) credits") }
                    if let remaining = info.data.limit_remaining { parts.append("\(money(remaining)) left on key") }
                    set(.ok(parts.isEmpty ? "key accepted" : parts.joined(separator: ", ")))
                }
            } catch {
                set(.problem(Self.explain(error)))
            }
        }
    }

    private func set(_ health: AIHealth) {
        Store.shared.aiHealth = health
        if case .problem(let why) = health { Log.write("health problem: \(why)") }
    }

    private func money(_ dollars: Double) -> String { String(format: "$%.2f", dollars) }

    private func get<T: Decodable>(_ url: String, key: String) async throws -> T {
        var req = URLRequest(url: URL(string: url)!)
        req.timeoutInterval = 15
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw Failure.http("OpenRouter", code, String(decoding: data.prefix(300), as: UTF8.self)) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Plain-language reason a request failed.
    private static func explain(_ error: Error) -> String {
        if case Failure.http(_, let code, let body) = error {
            switch code {
            case 401: return "the key was rejected. Paste it again in Settings"
            case 402: return "OpenRouter says you're out of credits. Add credits at openrouter.ai/settings/credits"
            case 403: return "OpenRouter refused the request (key disabled or limit reached)"
            case 429: return "rate limited by OpenRouter, will retry"
            default: return "OpenRouter error \(code): \(body.prefix(120))"
            }
        }
        if (error as NSError).domain == NSURLErrorDomain { return "can't reach OpenRouter (offline?)" }
        return error.localizedDescription
    }

    private struct KeyInfo: Decodable {
        struct Data: Decodable {
            let usage: Double?
            let limit: Double?
            let limit_remaining: Double?
        }
        let data: Data
    }

    private struct Credits: Decodable {
        struct Data: Decodable {
            let total_credits: Double
            let total_usage: Double
        }
        let data: Data
    }

    /// Built at each read, so the Distracted list in Settings is what "break" follows.
    private var system: String { """
    You watch one person's Mac screen to help them stay on task. You get a screenshot, the app and window \
    title in front, the task they said they are on (with the places they have already used for it), and the \
    tasks they parked when they jumped away.

    Decide what they are doing right now. Reply with one JSON object and nothing else:
    {"verdict": "same" | "parked" | "new" | "break", "parked_id": string or null, "task_name": string or null, \
    "doing": string, "confidence": number}

    - same: still the current task, even in another app (docs, reference, a terminal, a chat about that same work).
    - parked: they went back to one of the parked tasks. Put its id in parked_id.
    - new: a different piece of work. task_name is a short name for it, 2 to 6 words, like a to-do item, \
    named from what is on screen (the document, ticket, page or person), not from the app.
    - break: not work; they call it Distracted. \(distractingLine)Also social feeds (a LinkedIn feed too), \
    news, video, shopping, personal chat. Use break even when a post is loosely about their work.
    - task_name is null for same, parked and break.
    - doing: one specific sentence about what is on screen (file, document, page, section, person). It is shown \
    later as "where you left off", so name the exact thing.
    - confidence: 0 to 1. Use 0.75 or more only when the screen makes it clear.
    """ }

    /// "Anything on their Distracted list: X, Reddit. ", or nothing when the list is empty.
    private var distractingLine: String {
        let list = Prefs.distracting
        return list.isEmpty ? "" : "Anything on their Distracted list: \(list.joined(separator: ", ")). "
    }

    func read(place: Place, bounds: CGRect?, current: FocusTask?, parked: [FocusTask]) async -> AIRead? {
        guard let route = Self.route() else { return nil }
        let store = Store.shared
        do {
            let jpeg = try await Capture.screenshotJPEG(near: bounds)
            let started = Date()
            let text = try await chat(route, [
                ["role": "system", "content": system],
                ["role": "user", "content": [
                    ["type": "text", "text": context(place: place, current: current, parked: parked)],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(jpeg.base64EncodedString())"]],
                ]],
            ])
            guard let json = Self.firstJSONObject(in: text) else { throw Failure.unreadable }
            let read = try JSONDecoder().decode(AIRead.self, from: Data(json.utf8))
            let secs = String(format: "%.1f", Date().timeIntervalSince(started))
            store.aiStatus = "Last read \(Date().formatted(date: .omitted, time: .shortened)): \(read.verdict), \(secs)s"
            Log.write("ai \(read.verdict) \(read.confidence ?? 0) \"\(read.task_name ?? "")\" | \(read.doing ?? "")")
            if case .ok = store.aiHealth {} else { store.aiHealth = .ok("last read worked, \(secs)s") }
            return read
        } catch {
            store.aiStatus = "Error: \(error.localizedDescription)"
            Log.write("ai error \(error)")
            // Say why right away, then ask the provider for the full picture (balance, key limit).
            set(.problem(Self.explain(error)))
            Task { await checkHealth() }
            return nil
        }
    }

    /// Sends one chat request to the chosen provider and returns the reply text.
    private func chat(_ route: (url: URL, secret: String), _ messages: [[String: Any]]) async throws -> String {
        let body: [String: Any] = [
            "model": Prefs.model,
            // The answer is a short JSON object; keep the reservation and thinking small.
            "max_tokens": 600,
            "reasoning": ["effort": "low"],
            "messages": messages,
        ]
        var req = URLRequest(url: route.url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("Bearer \(route.secret)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Sidetrack", forHTTPHeaderField: "X-Title")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw Failure.http(Prefs.provider.label, code, String(decoding: data.prefix(300), as: UTF8.self))
        }
        guard let text = try JSONDecoder().decode(ChatResponse.self, from: data).choices.first?.message.content else {
            throw Failure.unreadable
        }
        return text
    }

    // MARK: Spoken answers

    /// Voice mode can ask the AI without screen access: it only reads the words.
    var canInterpret: Bool { Prefs.aiEnabled && Self.route() != nil }

    /// The instructions for a spoken answer, listing only what can be said to this check-in (`VoiceCommand`).
    private func voiceSystem(_ commands: [VoiceCommand]) -> String {
        let ids = commands.map { "\"\($0.id)\"" }.joined(separator: " | ")
        return """
        Someone answered a check-in ("are you still on the same task?") by speaking. You get the app in front, \
        the task they were on, the tasks they jumped away from, and their words. Work out which answer they mean. \
        Reply with one JSON object and nothing else:
        {"action": \(ids), "task_id": string or null, "task_name": string or null, "finished": boolean, \
        "minutes": number or null}

        """ + commands.map { "- \($0.id): \($0.meaning)" }.joined(separator: "\n")
    }

    func interpret(_ heard: String, _ c: CheckIn) async -> VoiceRead? {
        guard Prefs.aiEnabled, let route = Self.route() else { return nil }
        do {
            let text = try await chat(route, [
                ["role": "system", "content": voiceSystem(VoiceCommand.choices(for: c))],
                ["role": "user", "content": context(place: c.place, current: c.current, parked: c.jumpedFrom) + "\nThey said: \"\(heard)\""],
            ])
            guard let json = Self.firstJSONObject(in: text) else { throw Failure.unreadable }
            let read = try JSONDecoder().decode(VoiceRead.self, from: Data(json.utf8))
            Log.write("voice ai \(read.action) \"\(read.task_name ?? "")\"")
            return read
        } catch {
            Log.write("voice ai error \(error)")
            return nil
        }
    }

    private func context(place: Place, current: FocusTask?, parked: [FocusTask]) -> String {
        var lines = [
            "Front app: \(place.appName)",
            "Window title: \(place.title.isEmpty ? "(none)" : place.title)",
        ]
        if let page = place.page { lines.append("Page open: \(page)") }
        if let c = current {
            lines.append("Current task: \(c.name)")
            if !c.places.isEmpty {
                lines.append("Places already part of it: " + c.places.suffix(12).map(\.label).joined(separator: "; "))
            }
            if let note = c.note { lines.append("Last seen doing: \(note)") }
        } else {
            lines.append("Current task: none")
        }
        if parked.isEmpty {
            lines.append("Parked tasks: none")
        } else {
            lines.append("Parked tasks:")
            for t in parked.prefix(15) {
                lines.append("- id \(t.id.uuidString): \(t.name)" + (t.note.map { " (was: \($0))" } ?? ""))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func firstJSONObject(in text: String) -> String? {
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close else { return nil }
        return String(text[open...close])
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
        }
        let choices: [Choice]
    }

    enum Failure: LocalizedError {
        case http(String, Int, String)
        case unreadable
        var errorDescription: String? {
            switch self {
            case .http(let provider, let code, let body): return "\(provider) \(code): \(body)"
            case .unreadable: return "The model's reply was not JSON"
            }
        }
    }
}
