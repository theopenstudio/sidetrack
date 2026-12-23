import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// Settings, one page per category. Every explanation comes from the help catalog (`Help.swift`).
enum SettingsPage: Hashable, Identifiable {
    case category(HelpCategory)
    case help

    var id: String { title }
    var title: String {
        switch self {
        case .category(let c): return c.title
        case .help: return "Help"
        }
    }
    var icon: String {
        switch self {
        case .category(let c): return c.icon
        case .help: return "book"
        }
    }
    static let all: [SettingsPage] = HelpCategory.allCases.map { .category($0) } + [.help]
}

/// Which page Settings shows, so other parts of the app can open it on one.
@MainActor
final class SettingsRouter: ObservableObject {
    static let shared = SettingsRouter()
    @Published var page: SettingsPage? = .category(.general)
}

struct SettingsView: View {
    @ObservedObject var store: Store
    @ObservedObject private var router = SettingsRouter.shared

    var body: some View {
        let page = router.page
        NavigationSplitView {
            List(SettingsPage.all, selection: $router.page) { p in
                Label(p.title, systemImage: p.icon).tag(p)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            Group {
                switch page ?? .category(.general) {
                case .category(.general): GeneralSettings()
                case .category(.checkIns): CheckInSettings()
                case .category(.distracted): DistractedSettings()
                case .category(.voice): VoiceSettings()
                case .category(.todo): TodoSettings(todoist: .shared)
                case .category(.ai): AISettings(store: store)
                case .category(.tracking): TrackingSettings()
                case .category(.apps): IgnoredAppsSettings(store: store)
                case .help: HelpPage()
                }
            }
            .navigationTitle(page?.title ?? "Settings")
        }
        .frame(minWidth: 760, minHeight: 600)
    }
}

/// A control with its explanation from the catalog underneath.
private struct Setting<Control: View>: View {
    let help: String
    @ViewBuilder var control: () -> Control

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            control()
            HelpText(help)
        }
        .padding(.vertical, 2)
    }
}

/// The category's opening explanation, at the top of its page.
private struct Intro: View {
    let id: String
    var body: some View {
        if let entry = Help.entry(id) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.headline)
                Text(entry.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }
}

private func minutes(_ value: Double) -> String { value == 1 ? "1 min" : "\(Int(value)) min" }

private struct GeneralSettings: View {
    @AppStorage("showMetrics") private var showMetrics = true
    @AppStorage("menuBarTime") private var menuBarTime = true
    @AppStorage("menuBarTask") private var menuBarTask = false
    @AppStorage("menuBarTaskChars") private var menuBarTaskChars = 16
    @AppStorage("menuBarJumped") private var menuBarJumped = false
    @AppStorage(DockTile.defaultsKey) private var showInDock = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section { Intro(id: "general.overview"); Intro(id: "general.panel") }
            Section("Getting started") {
                Setting(help: "general.onboarding") {
                    Button("Show onboarding") {
                        Windows.closeSettings()
                        Onboarding.shared.start(again: true)
                    }
                }
                Setting(help: "general.tutorial") {
                    Button("Take the tutorial") {
                        Windows.closeSettings()
                        Tutorial.shared.start()
                    }
                }
            }
            Section("Opening Sidetrack") {
                Setting(help: "general.shortcut") { LabeledContent("Shortcut from anywhere") { ShortcutRecorder() } }
                Setting(help: "general.login") {
                    Toggle("Open at login", isOn: $openAtLogin)
                        .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
                }
            }
            Section("Menu bar") {
                Setting(help: "general.menubar-task") {
                    Toggle("Task name", isOn: $menuBarTask)
                    if menuBarTask {
                        Stepper("Cut it to \(menuBarTaskChars) characters", value: $menuBarTaskChars, in: 6...40, step: 2)
                    }
                }
                Setting(help: "general.menubar-time") { Toggle("Time on the task", isOn: $menuBarTime) }
                Setting(help: "general.menubar-jumped") { Toggle("How many things you jumped from", isOn: $menuBarJumped) }
            }
            Section("What it shows") {
                Setting(help: "general.numbers") { Toggle("Today's numbers in the panel", isOn: $showMetrics) }
                Setting(help: "general.dock") {
                    Toggle("Show in the Dock", isOn: $showInDock)
                        .onChange(of: showInDock) { _, _ in DockTile.shared?.apply() }
                }
            }
            Section("Data") {
                Setting(help: "general.data") {
                    HStack {
                        Button("Show data folder") { NSWorkspace.shared.activateFileViewerSelecting([Paths.dataDir]) }
                        Button("Open dashboard") { Windows.showDashboard() }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.write("login item: \(error)")
            openAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct CheckInSettings: View {
    @AppStorage("settleSeconds") private var settleSeconds = 20.0
    @AppStorage("glanceMinutes") private var glanceMinutes = 15.0
    @AppStorage("noTaskAskMinutes") private var noTaskAskMinutes = 10.0
    @AppStorage("closeOnClickAway") private var closeOnClickAway = true
    @AppStorage("sleepDefault") private var sleepDefault = SleepLength.halfHour.rawValue
    @AppStorage("autoResumeSeconds") private var autoResumeSeconds = 5.0

    var body: some View {
        Form {
            Section { Intro(id: "checkins.overview") }
            Section("Sleep") {
                Intro(id: "checkins.sleep")
                Setting(help: "checkins.sleep-default") {
                    Picker("Clicking the moon sleeps for", selection: $sleepDefault) {
                        ForEach(SleepLength.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                }
            }
            Section("When to ask") {
                Setting(help: "checkins.settle") {
                    Stepper("Wait \(Int(settleSeconds))s somewhere new before asking", value: $settleSeconds, in: 5...300, step: 5)
                }
                Setting(help: "checkins.no-task") {
                    Stepper("With no task, ask at most every \(minutes(noTaskAskMinutes))", value: $noTaskAskMinutes, in: 1...120)
                }
            }
            Section("Going back") {
                Setting(help: "checkins.auto-back") {
                    Stepper(autoResumeSeconds < 1 ? "When I go back to a task I jumped from, ask"
                                                  : "When I go back to a task I jumped from, switch to it after \(Int(autoResumeSeconds))s unless I press esc",
                            value: $autoResumeSeconds, in: 0...10)
                }
            }
            Section("After you answer") {
                Setting(help: "checkins.glance-minutes") {
                    Stepper("After closing a check-in, leave that window alone for \(minutes(glanceMinutes))", value: $glanceMinutes, in: 1...240, step: 5)
                }
            }
            Section("The panel") {
                Setting(help: "checkins.click-away") { Toggle("Close the panel I opened when I click elsewhere", isOn: $closeOnClickAway) }
            }
            Section("The answers") {
                ForEach(["checkins.still-on", "checkins.finished", "checkins.switch", "checkins.looks-new", "checkins.new-task",
                         "checkins.glance", "distracted.button", "checkins.ignore"], id: \.self) { Intro(id: $0) }
            }
        }
        .formStyle(.grouped)
    }
}

/// Time lost to feeds, videos, shopping and chat: the countdown, the quiet after, and what counts as distracting.
private struct DistractedSettings: View {
    // The keys are from when this was called Sidetracked, so earlier settings carry over.
    @AppStorage("autoSidetrackSeconds") private var autoSeconds = 5.0
    @AppStorage("sidetrackMinutes") private var quietMinutes = 30.0
    @AppStorage("distracting") private var raw = Distracting.defaults.joined(separator: "\n")
    @State private var adding = ""

    private var entries: [String] { Distracting.parse(raw) }

    var body: some View {
        Form {
            Section { Intro(id: "distracted.overview"); Intro(id: "distracted.button") }
            Section("When it looks distracting") {
                Setting(help: "distracted.auto") {
                    Stepper(autoSeconds < 1 ? "Only say it looks distracting"
                                            : "Mark Distracted after \(Int(autoSeconds))s unless I press esc",
                            value: $autoSeconds, in: 0...10)
                }
                Setting(help: "distracted.quiet-minutes") {
                    Stepper("After Distracted, leave that window alone for \(minutes(quietMinutes))", value: $quietMinutes, in: 5...240, step: 5)
                }
            }
            Section("What counts as distracting") {
                HelpText("distracted.list")
                if entries.isEmpty {
                    Text("Nothing listed. The AI still spots feeds, videos, shopping and chat.").foregroundStyle(.secondary)
                }
                ForEach(entries, id: \.self) { entry in
                    HStack {
                        Text(entry)
                        Spacer()
                        Button("Remove") { save(entries.filter { $0 != entry }) }
                    }
                }
                HStack {
                    TextField("App or site, like Reddit", text: $adding)
                        .onSubmit(add)
                    Button("Add", action: add).disabled(adding.trimmed.isEmpty)
                }
                if Set(entries) != Set(Distracting.defaults) {
                    Button("Back to the defaults") { save(Distracting.defaults) }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        guard !adding.trimmed.isEmpty else { return }
        save(entries + [adding.trimmed])
        adding = ""
    }

    private func save(_ list: [String]) { raw = list.joined(separator: "\n") }
}

private struct TodoSettings: View {
    @ObservedObject var todoist: Todoist
    @AppStorage("todoistEnabled") private var enabled = true
    @State private var tokenDraft = ""
    @State private var useToken = false

    var body: some View {
        Form {
            Section { Intro(id: "todo.overview") }
            Section("Todoist") {
                if todoist.hasToken {
                    HStack(alignment: .top) {
                        Circle().fill(todoist.problem == nil && todoist.fetchedAt != nil ? Color.green : Color.orange)
                            .frame(width: 7, height: 7).padding(.top, 5)
                        Text(status).font(.callout)
                        Spacer()
                        Button("Check now") { todoist.refresh(force: true) }.controlSize(.small)
                        Button("Disconnect") { todoist.disconnect() }.controlSize(.small)
                    }
                } else {
                    Setting(help: "todo.token") {
                        HStack(spacing: 10) {
                            Button { todoist.signIn() } label: {
                                Label("Sign in with Todoist", systemImage: "checklist")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(TodoRow.red)
                            .disabled(todoist.signingIn || !Todoist.canSignIn)
                            if todoist.signingIn { ProgressView().controlSize(.small) }
                        }
                        if !Todoist.canSignIn {
                            Text("OAuth sign-in is not configured for this build. Use a personal API token below.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let problem = todoist.problem {
                            Text(problem).font(.caption).foregroundStyle(.orange)
                        }
                    }
                    DisclosureGroup("Use an API token instead", isExpanded: $useToken) {
                        HStack {
                            SecureField("Todoist API token", text: $tokenDraft)
                            Button("Save") {
                                todoist.saveToken(tokenDraft)
                                tokenDraft = ""
                            }
                            .disabled(tokenDraft.trimmed.isEmpty)
                        }
                        Link("Find your token in Todoist", destination: Todoist.tokenPage).font(.caption)
                    }
                    .font(.callout)
                }
                Setting(help: "todo.drawer") { Toggle("Show your to-do list in the panel", isOn: $enabled) }
            }
            Section {
                Intro(id: "todo.done")
                Intro(id: "todo.later")
            }
        }
        .formStyle(.grouped)
    }

    private var status: String {
        if let problem = todoist.problem { return problem }
        guard todoist.fetchedAt != nil else { return "Checking…" }
        return "Connected · \(todoist.today.count) today, \(todoist.inbox.count) in your Inbox"
    }
}

private struct VoiceSettings: View {
    @AppStorage("holdToTalkSubmits") private var holdToTalkSubmits = true
    @AppStorage("holdDelay") private var holdDelay = 0.25
    @AppStorage("undoSeconds") private var undoSeconds = 5.0
    @AppStorage("voiceMode") private var voiceMode = false
    @AppStorage("voiceAutoListen") private var voiceAutoListen = false
    @AppStorage("lockInSeconds") private var lockInSeconds = 3.0
    @AppStorage("voicePauseSeconds") private var voicePauseSeconds = 1.4

    var body: some View {
        Form {
            Section { Intro(id: "voice.overview"); Intro(id: "voice.push-to-talk") }
            Section("Hold to talk") {
                Setting(help: "voice.hold-submits") { Toggle("Submit what I said when I let go", isOn: $holdToTalkSubmits) }
                Setting(help: "voice.undo") {
                    Stepper(undoSeconds < 1 ? "Counts at once when I let go" : "\(Int(undoSeconds))s to take it back after I let go",
                            value: $undoSeconds, in: 0...10).disabled(!holdToTalkSubmits)
                }
                Setting(help: "voice.hold-delay") {
                    Stepper(String(format: "Hold %.2fs before it listens", holdDelay), value: $holdDelay, in: 0.1...0.8, step: 0.05)
                }
            }
            Section("Voice mode") {
                Setting(help: "voice.mode") { Toggle("Answer check-ins by talking", isOn: $voiceMode) }
                Setting(help: "voice.auto-listen") {
                    Toggle("Start listening when a check-in pops up", isOn: $voiceAutoListen).disabled(!voiceMode)
                }
                Setting(help: "voice.lock-in") {
                    Stepper("Do it \(Int(lockInSeconds))s after showing what I said", value: $lockInSeconds, in: 1...6).disabled(!voiceMode)
                }
                Setting(help: "voice.pause") {
                    Stepper(String(format: "Done talking after %.1fs of quiet", voicePauseSeconds), value: $voicePauseSeconds,
                            in: 0.8...4, step: 0.2).disabled(!voiceMode)
                }
            }
            Section { Intro(id: "voice.phrases") }
        }
        .formStyle(.grouped)
    }
}

private struct AISettings: View {
    @ObservedObject var store: Store
    @AppStorage("aiEnabled") private var aiEnabled = true
    @AppStorage("model") private var model = Prefs.defaultModel
    @AppStorage("provider") private var provider = AIProvider.openRouter
    @AppStorage("serverURL") private var serverURL = ""
    @AppStorage("aiSureThreshold") private var aiSureThreshold = 0.75
    @State private var keyDraft = ""
    @State private var hasKey = Prefs.secret != nil
    @State private var screenOK = Capture.hasPermission
    @AppStorage("readPages") private var readPages = true
    @State private var accessOK = PageInfo.isTrusted
    @State private var testResult = ""

    var body: some View {
        Form {
            Section { Intro(id: "ai.overview") }
            Section("Screen access") {
                Setting(help: "ai.screen") {
                    HStack(alignment: .top) {
                        Image(systemName: screenOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(screenOK ? .green : .orange)
                        Text(screenOK ? "Screen Recording is on." : "Screen Recording is off.")
                        Spacer()
                        if !screenOK {
                            Button("Grant access") {
                                Capture.request()
                                Capture.openPrivacySettings()
                            }
                            Button("Check again") { screenOK = Capture.hasPermission }
                        }
                    }
                }
                if !screenOK {
                    Text("After you turn it on, quit and reopen Sidetrack.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Browsers and apps like Claude and Slack") {
                Setting(help: "ai.pages") {
                    Toggle("Tell their windows and tabs apart by the chat, channel or page that's open", isOn: $readPages)
                }
                Setting(help: "ai.accessibility") {
                    HStack(alignment: .top) {
                        Image(systemName: accessOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(accessOK ? .green : .orange)
                        Text(accessOK ? "Accessibility is on." : "Accessibility is off.")
                        Spacer()
                        if !accessOK {
                            Button("Grant access") {
                                PageInfo.request()
                                PageInfo.openPrivacySettings()
                            }
                            Button("Check again") { accessOK = PageInfo.isTrusted }
                        }
                    }
                }
            }
            Section("Reading the screen") {
                Setting(help: "ai.enabled") { Toggle("Read the screen at check-ins", isOn: $aiEnabled) }
                Setting(help: "ai.sure") {
                    LabeledContent("Skip the question when \(Int((aiSureThreshold * 100).rounded()))% sure") {
                        Slider(value: $aiSureThreshold, in: 0.5...0.95, step: 0.05).frame(width: 180)
                    }
                }
                Setting(help: "ai.status") {
                    HStack(alignment: .top) {
                        Circle().fill(statusColor).frame(width: 7, height: 7).padding(.top, 5)
                        Text(store.aiHealth.text).font(.callout)
                        Spacer()
                        Button("Check now") { Task { await AIClient.shared.checkHealth() } }.controlSize(.small)
                    }
                }
            }
            Section("Provider") {
                Setting(help: "ai.provider") {
                    Picker("Provider", selection: $provider) {
                        ForEach(AIProvider.allCases) { Text($0.label).tag($0) }
                    }
                    .onChange(of: provider) { _, p in
                        hasKey = Prefs.secret(for: p) != nil
                        Task { await AIClient.shared.checkHealth() }
                    }
                }
                if provider == .sidetrack {
                    Text("Sidetrack's own server isn't live yet. Use your own OpenRouter key for now.")
                        .font(.caption).foregroundStyle(.orange)
                    TextField("Server URL", text: $serverURL)
                }
                HStack {
                    SecureField(hasKey ? "Saved in your Keychain. Paste a new one to replace it."
                                       : provider == .openRouter ? "OpenRouter API key" : "Account token",
                                text: $keyDraft)
                    Button("Save") {
                        Prefs.saveSecret(keyDraft, for: provider)
                        keyDraft = ""
                        hasKey = Prefs.secret(for: provider) != nil
                        Task { await AIClient.shared.checkHealth() }
                    }
                    .disabled(keyDraft.trimmed.isEmpty)
                    if hasKey {
                        Button("Remove") {
                            Prefs.saveSecret("", for: provider)
                            hasKey = Prefs.secret(for: provider) != nil
                        }
                    }
                }
                if provider == .openRouter {
                    Setting(help: "ai.model") {
                        TextField("Model", text: $model)
                        Text("Default \(Prefs.defaultModel).").font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(alignment: .top) {
                    Button("Test on current screen", action: test).disabled(!hasKey || !screenOK)
                    Text(testResult.isEmpty ? store.aiStatus : testResult)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(4)
                }
            }
            Section { Intro(id: "ai.privacy") }
        }
        .formStyle(.grouped)
        .onAppear {
            screenOK = Capture.hasPermission
            accessOK = PageInfo.isTrusted
        }
    }

    private var statusColor: Color {
        switch store.aiHealth {
        case .ok: return .green
        case .problem: return .orange
        case .unknown, .checking: return .gray
        }
    }

    private func test() {
        testResult = "Reading…"
        let place = store.place ?? Place(bundleID: "unknown", appName: "Unknown", title: "")
        Task {
            let read = await AIClient.shared.read(place: place, bounds: nil, current: store.current, parked: store.parked)
            if let read {
                testResult = "\(read.verdict) (\(Int((read.confidence ?? 0) * 100))%): \(read.doing ?? "")"
            } else {
                testResult = store.aiStatus
            }
        }
    }
}

private struct TrackingSettings: View {
    @AppStorage("idleMinutes") private var idleMinutes = 5.0
    @AppStorage("summaryMinutes") private var summaryMinutes = 5.0
    @AppStorage("stretchGapMinutes") private var stretchGapMinutes = 2.0
    @AppStorage("historyDays") private var historyDays = 30.0

    var body: some View {
        Form {
            Section { Intro(id: "tracking.overview") }
            Section("Counting") {
                Setting(help: "tracking.idle") {
                    Stepper("Away after \(minutes(idleMinutes)) with no input", value: $idleMinutes, in: 1...60)
                }
                Setting(help: "tracking.stretch-gap") {
                    Stepper("A gap over \(minutes(stretchGapMinutes)) ends a stretch", value: $stretchGapMinutes, in: 1...30)
                }
                Setting(help: "tracking.note") {
                    Stepper("Refresh the \"left off\" note every \(minutes(summaryMinutes))", value: $summaryMinutes, in: 1...60)
                }
            }
            Section("History") {
                Setting(help: "tracking.history") {
                    Stepper("Keep \(Int(historyDays)) days", value: $historyDays, in: 7...365, step: 7)
                }
            }
            Section("The numbers") {
                ForEach(["tracking.focused", "tracking.off-task", "tracking.distracted", "tracking.jumps", "tracking.longest"], id: \.self) { Intro(id: $0) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct IgnoredAppsSettings: View {
    @ObservedObject var store: Store

    var body: some View {
        Form {
            Section { Intro(id: "apps.ignored") }
            Section("While on a task") {
                let tasks = store.s.tasks.filter { !($0.ignoredApps ?? []).isEmpty && ($0.status == .active || $0.status == .parked) }
                if tasks.isEmpty {
                    Text("None. \"While on\" under Ignore adds one, and it goes when the task is done.").foregroundStyle(.secondary)
                }
                ForEach(tasks) { task in
                    ForEach(task.ignoredApps ?? [], id: \.self) { bundleID in
                        HStack {
                            AppIcon(bundleID: bundleID).frame(width: 16, height: 16)
                            Text(appName(bundleID))
                            Text("while on").foregroundStyle(.secondary)
                            TaskChip(name: task.name)
                            Spacer()
                            Button("Remove") { store.unignoreForNow(bundleID, task: task.id) }
                        }
                    }
                }
            }
            Section("Always") {
                if store.s.ignoredBundles.isEmpty {
                    Text("None yet.").foregroundStyle(.secondary)
                }
                ForEach(store.s.ignoredBundles, id: \.self) { bundleID in
                    HStack {
                        AppIcon(bundleID: bundleID).frame(width: 16, height: 16)
                        Text(appName(bundleID))
                        Spacer()
                        Button("Remove") { store.unignore(bundleID) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func appName(_ bundleID: String) -> String {
        if let site = Place.siteName(bundleID) { return site }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// Every catalog entry, searchable, grouped by category.
private struct HelpPage: View {
    @State private var query = ""

    var body: some View {
        let found = Help.search(query)
        Form {
            Section {
                TextField("Search help", text: $query)
            }
            ForEach(HelpCategory.allCases) { category in
                let entries = found.filter { $0.category == category }
                if !entries.isEmpty {
                    Section(category.title) {
                        ForEach(entries) { Intro(id: $0.id) }
                    }
                }
            }
            if found.isEmpty {
                Text("Nothing matches \"\(query)\".").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Click, then press a combination. esc cancels; a key without ⌃, ⌥ or ⌘ is refused.
struct ShortcutRecorder: View {
    @State private var shortcut = Prefs.shortcut
    @State private var recording = false
    @State private var picking = false
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(recording ? "Press the keys…" : shortcut?.label ?? "Off") {
                recording ? stop() : start()
            }
            .monospaced()
            // Other apps' global shortcuts (Raycast, ChatGPT, dictation tools) swallow their keys before Settings sees
            // them, so a combination they own can't be recorded by pressing it. This picks it from a list instead.
            if !recording {
                Button("Choose…") { picking = true }
                    .popover(isPresented: $picking, arrowEdge: .bottom) {
                        ShortcutPicker(current: shortcut) { save($0) }
                    }
            }
            if !recording, shortcut != nil {
                Button("Turn off") { save(nil) }
            }
            if !recording, shortcut != .standard {
                Button("Default") { save(.standard) }
            }
        }
        .onDisappear { stop() }
    }

    private func start() {
        recording = true
        HotKey.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if Int(event.keyCode) == 53 { stop(); return nil }  // esc
                guard let s = Shortcut(event) else { NSSound.beep(); return nil }
                save(s)
                return nil
            }
        }
    }

    private func save(_ s: Shortcut?) {
        Prefs.shortcut = s
        shortcut = s
        picking = false
        stop()
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        HotKey.shared.apply()
    }
}

/// Chooses a shortcut from lists instead of pressing it, so it works even when another app already owns the keys.
private struct ShortcutPicker: View {
    let current: Shortcut?
    let save: (Shortcut) -> Void
    @State private var control = false
    @State private var option = true
    @State private var shift = false
    @State private var command = false
    @State private var key = kVK_Space

    private static let keys: [(String, Int)] = [("Space", kVK_Space), ("Return", kVK_Return), ("Tab", kVK_Tab)]
        + [("A", 0), ("B", 11), ("C", 8), ("D", 2), ("E", 14), ("F", 3), ("G", 5), ("H", 4), ("I", 34), ("J", 38),
           ("K", 40), ("L", 37), ("M", 46), ("N", 45), ("O", 31), ("P", 35), ("Q", 12), ("R", 15), ("S", 1), ("T", 17),
           ("U", 32), ("V", 9), ("W", 13), ("X", 7), ("Y", 16), ("Z", 6),
           ("0", 29), ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("5", 23), ("6", 22), ("7", 26), ("8", 28), ("9", 25),
           ("F1", kVK_F1), ("F2", kVK_F2), ("F3", kVK_F3), ("F4", kVK_F4), ("F5", kVK_F5), ("F6", kVK_F6),
           ("F7", kVK_F7), ("F8", kVK_F8), ("F9", kVK_F9), ("F10", kVK_F10), ("F11", kVK_F11), ("F12", kVK_F12)]

    private var isFKey: Bool { (kVK_F1...kVK_F12).contains(key) || [kVK_F13, kVK_F14].contains(key) }
    private var valid: Bool { control || option || command || isFKey }

    private var chosen: Shortcut {
        var mods = 0, label = ""
        if control { mods |= controlKey; label += "⌃" }
        if option { mods |= optionKey; label += "⌥" }
        if shift { mods |= shiftKey; label += "⇧" }
        if command { mods |= cmdKey; label += "⌘" }
        return Shortcut(keyCode: key, modifiers: mods, label: label + (Self.keys.first { $0.1 == key }?.0 ?? "?"))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Any keys can be picked here, even ones another app already uses. If that app answers when you press them, pick others.")
                .font(.caption).foregroundStyle(.secondary).frame(width: 240, alignment: .leading)
            HStack(spacing: 12) {
                Toggle("⌃", isOn: $control)
                Toggle("⌥", isOn: $option)
                Toggle("⇧", isOn: $shift)
                Toggle("⌘", isOn: $command)
            }
            .toggleStyle(.checkbox)
            Picker("Key", selection: $key) {
                ForEach(Self.keys, id: \.1) { Text($0.0).tag($0.1) }
            }
            HStack {
                Text(chosen.label).monospaced().foregroundStyle(valid ? Color.primary : Color.secondary)
                Spacer()
                Button("Use this") { save(chosen) }.disabled(!valid).keyboardShortcut(.defaultAction)
            }
            if !valid { Text("Needs ⌃, ⌥ or ⌘ (or an F key).").font(.caption).foregroundStyle(.secondary) }
        }
        .padding(14)
        .onAppear {
            guard let c = current else { return }
            control = c.modifiers & controlKey != 0
            option = c.modifiers & optionKey != 0
            shift = c.modifiers & shiftKey != 0
            command = c.modifiers & cmdKey != 0
            key = c.keyCode
        }
    }
}
