import SwiftUI

/// What sits under the check-in in the one panel: more tasks you jumped from, today's numbers, and the footer.
struct MenuView: View {
    @ObservedObject var store: Store
    /// Tasks the check-in above already lists.
    var shownAbove: Set<UUID> = []
    @AppStorage("showMetrics") private var showMetrics = true
    @State private var showJumps = false
    @State private var giveFeedback = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if giveFeedback {
                FeedbackView(store: store) { giveFeedback = false }
            } else {
                if !moreBelowCheckIn.isEmpty { jumpedFrom }
                TodoDrawer(store: store, todoist: .shared)
                VStack(alignment: .leading, spacing: 8) {
                    if showMetrics { today }
                    footer
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
    }

    private var moreBelowCheckIn: [FocusTask] { store.parked.filter { !shownAbove.contains($0.id) } }

    /// Up to five rows show; more than that scrolls.
    @ViewBuilder private var jumpedFrom: some View {
        let parked = moreBelowCheckIn
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle("More you jumped from")
            if parked.count <= 5 {
                rows(parked)
            } else {
                ScrollView { rows(parked) }
                    .frame(height: 5 * ParkedRow.height)
            }
        }
    }

    private func rows(_ parked: [FocusTask]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(parked.enumerated()), id: \.element.id) { i, task in
                ParkedRow(task: task, isLast: false, store: store)
            }
        }
    }

    // MARK: The small stuff

    /// Today's numbers. Can be hidden in Settings.
    private var today: some View {
        HStack(spacing: 0) {
            Stat(value: store.focusToday.hm, label: "focused")
                .tip("Time in your task's own windows, or ones you said were part of it. Locked, asleep and idle don't count")
            Stat(value: "\(store.doneToday.count)", label: "done")
            Button { showJumps.toggle() } label: {
                Stat(value: "\(store.jumpsToday)", label: "jumps ⓘ")
            }
            .buttonStyle(.plain)
            .tip("Today's jumps")
            .popover(isPresented: $showJumps, arrowEdge: .bottom) { JumpLog(store: store) }
            Stat(value: store.longestToday.hm, label: "longest")
            Stat(value: store.offTaskToday.hm, label: "off task")
            Stat(value: store.distractedToday.hm, label: "distracted")
                .tip("Time you marked Distracted today, with the 🌀 or when \"You seem distracted\" ran out")
        }
        .padding(.vertical, 8)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
    }

    /// One quiet line at the very bottom: AI state on the left, the rarely used buttons grouped on the right.
    private var footer: some View {
        VStack(spacing: 4) {
            Divider().opacity(0.5)
            HStack(spacing: 0) {
                AIStatusRow(health: store.aiHealth)
                Spacer(minLength: 8)
                if let key = Prefs.shortcut?.label {
                    Text(key)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 4)
                        .tip(Prefs.voiceMode ? "Press \(key) to answer by talking" : "Press \(key) to answer with the keyboard")
                }
                SleepButton(store: store)
                FooterButton(icon: "bubble.left.fill", help: "Send feedback") { giveFeedback = true }
                FooterButton(icon: "gearshape.fill", help: "Settings") { Windows.showSettings() }
                FooterButton(icon: "power", help: "Quit Sidetrack") { NSApp.terminate(nil) }
            }
        }
    }
}

/// A small, unlabeled icon for the footer. The tooltip names it.
struct FooterButton: View {
    let icon: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .tip(help)
    }
}

/// The moon in the footer. A click sleeps for the length set in Settings; the arrow beside it has the others.
/// (A SwiftUI `Menu` draws nothing in this panel, so the lengths are a popover.)
struct SleepButton: View {
    @ObservedObject var store: Store
    @State private var pickLength = false

    var body: some View {
        HStack(spacing: 0) {
            FooterButton(icon: store.isAsleep ? "moon.zzz.fill" : "moon.zzz",
                         help: store.isAsleep ? "Sleeping \(store.sleepText). Click to wake it"
                                              : "Sleep for \(Prefs.sleepDefault.label.lowercased()): no check-ins") {
                if store.isAsleep { store.wake() } else { sleep(Prefs.sleepDefault) }
            }
            Button { pickLength.toggle() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(Pressable())
            .focusEffectDisabled()
            .tip("Sleep for…")
            .popover(isPresented: $pickLength, arrowEdge: .bottom) { lengths }
        }
    }

    private var lengths: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Sleep for").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 2)
            ForEach(SleepLength.allCases) { length in
                Button { sleep(length) } label: {
                    HStack {
                        Text(length.label)
                        Spacer(minLength: 12)
                        if length == Prefs.sleepDefault { Text("default").font(.caption).foregroundStyle(.tertiary) }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(width: 200)
    }

    private func sleep(_ length: SleepLength) {
        pickLength = false
        store.sleep(length)
        CheckInController.shared.close()
    }
}

/// At the top of the panel while sleep mode is on.
struct SleepBanner: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "moon.zzz.fill").font(.title3).foregroundStyle(Tint.indigo)
            VStack(alignment: .leading, spacing: 1) {
                Text("Sleeping \(store.sleepText)").fontWeight(.semibold)
                Text("No check-ins or screen reads till then").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            QuickAction(icon: "sun.max.fill", title: "Wake up", tint: Tint.indigo, filled: true,
                        help: "Start checking in again") { store.wake() }
        }
        .padding(12)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .padding(.horizontal, 18)
        .padding(.top, 18)
    }
}

/// Every switch today, newest first.
struct JumpLog: View {
    @ObservedObject var store: Store

    var body: some View {
        let jumps = Array(store.todayJumps.reversed())
        VStack(alignment: .leading, spacing: 8) {
            Text("\(store.jumpsToday) jumps today").font(.headline)
            Text("A jump is leaving unfinished work for something else.").font(.caption).foregroundStyle(.secondary)
            if jumps.isEmpty {
                Text("None yet.").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(jumps.enumerated()), id: \.offset) { _, jump in
                            HStack(alignment: .firstTextBaseline) {
                                Text(jump.at, style: .time).monospacedDigit().foregroundStyle(.secondary)
                                    .frame(width: 64, alignment: .leading)
                                Text(store.describe(jump)).lineLimit(2)
                                if jump.isJump {
                                    Text("jump").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                                }
                            }
                            .font(.callout)
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

struct ParkedRow: View {
    static let height: CGFloat = 52
    let task: FocusTask
    let isLast: Bool
    @ObservedObject var store: Store

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if task.carriedOver {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .tip("Carried over from an earlier day")
                    }
                    Text(task.name).fontWeight(isLast ? .semibold : .regular).lineLimit(1)
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            RoundButton(icon: "arrow.uturn.backward", tint: Tint.blue, size: 28, help: "Go back to this") {
                CheckInController.shared.swap { store.resume(task.id, bringForward: true) }
            }
            RoundButton(icon: "checkmark", tint: Tint.green, size: 28, help: "Mark done") { store.complete(task.id) }
        }
        .padding(.horizontal, 10)
        .frame(height: ParkedRow.height - 4)
        .background {
            if isLast { Pane(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)) }
        }
        .padding(.vertical, 2)
        .contextMenu {
            Button("Drop it") { store.drop(task.id) }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let at = task.parkedAt {
            parts.append("left \(store.now.timeIntervalSince(at).hm) ago")
        } else {
            parts.append("queued")
        }
        if let note = task.note { parts.append(note) }
        return parts.joined(separator: " · ")
    }
}

/// A dot and one line saying whether AI reads are going through. Click to open Settings.
struct AIStatusRow: View {
    let health: AIHealth

    var body: some View {
        Button { Windows.showSettings() } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(health.short)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .tip({ if case .problem = health { return health.text } else { return "Open Settings" } }())
    }

    private var color: Color {
        switch health {
        case .ok: return .green
        case .problem: return .orange
        case .unknown, .checking: return .gray
        }
    }
}

/// Your to-do list, pinned under Up next: Today first, the Inbox one tab over. A click puts a task at the end of
/// Up next and the drawer stays open, so you can add a few. Open or shut is yours and sticks; it opens by itself
/// only when Up next runs empty (`Store.mutate`). Shows nothing until Todoist is connected in Settings.
struct TodoDrawer: View {
    @ObservedObject var store: Store
    @ObservedObject var todoist: Todoist
    @AppStorage("todoDrawerOpen") private var open = true
    @AppStorage("todoTab") private var tab = "today"
    @AppStorage("todoistEnabled") private var enabled = true

    static let maxRows = 5

    /// The tutorial's sample stands in for Today, with an empty Inbox.
    private var today: [TodoItem] { todoist.sample ?? todoist.today }
    private var inbox: [TodoItem] { todoist.sample == nil ? todoist.inbox : [] }

    private var items: [TodoItem] {
        let taken = store.linked
        return (tab == "inbox" ? inbox : today).filter { !taken.contains(.todoist($0.id)) }
    }

    private var todayLeft: Int {
        let taken = store.linked
        return today.filter { !taken.contains(.todoist($0.id)) }.count
    }

    var body: some View {
        if todoist.sample != nil || (enabled && todoist.hasToken && todoist.fetchedAt != nil) {
            VStack(alignment: .leading, spacing: 6) {
                header
                if open {
                    HStack(spacing: 4) {
                        tabButton("Today", "today")
                        tabButton("Inbox", "inbox")
                    }
                    list
                }
            }
        }
    }

    private var header: some View {
        Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                Text("Add from your to-do list").font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                if !open, todayLeft > 0 {
                    Text("\(todayLeft) today").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .tip(open ? "Tuck it away. It stays shut until you open it, or Up next runs empty" : "Today's tasks from Todoist")
    }

    private func tabButton(_ title: String, _ key: String) -> some View {
        Button { tab = key } label: {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(tab == key ? Color.primary : Color.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background {
                    if tab == key { Capsule().fill(Color.primary.opacity(0.08)) }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    @ViewBuilder private var list: some View {
        let rows = items
        if rows.isEmpty {
            Text(tab == "inbox" ? "Your Inbox is clear" : "Nothing else due today")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
        } else {
            let stack = VStack(spacing: 0) {
                ForEach(rows) { todo in
                    TodoRow(todo: todo) { CheckInController.shared.queue(todo) }
                }
            }
            if rows.count > Self.maxRows {
                ScrollView { stack }.frame(height: CGFloat(Self.maxRows) * TodoRow.height)
            } else {
                stack
            }
        }
    }
}

/// One to-do: an open circle, its name, its project (or "overdue"). Hover shows a + ; a click adds it to Up next.
struct TodoRow: View {
    static let height: CGFloat = 32
    /// Todoist's own red, so these read as borrowed from there.
    static let red = Color(red: 0.89, green: 0.26, blue: 0.2)
    let todo: TodoItem
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle").font(.system(size: 13)).foregroundStyle(Self.red)
            Text(todo.name).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if !todo.detail.isEmpty {
                Text(todo.detail)
                    .font(.caption)
                    .foregroundStyle(todo.overdue ? Tint.red : Color.secondary)
                    .lineLimit(1)
            }
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Tint.blue)
                .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .frame(height: Self.height)
        .background {
            if hovering { RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)) }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: add)
        .onHover { hovering = $0 }
        .tip("Add to Up next")
    }
}

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
    }
}

struct Stat: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 1) {
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Starting something new, in its own glass bar hanging just under the panel (`StatusBar` places it).
/// The same bar sits under a check-in and under the menu: a check-in's typed or spoken text lives here too.
/// Tooltips and voice hints open below the bar, in the window's clear strip, so the bar stays a single line.
struct NewTaskBar: View {
    @ObservedObject var store: Store
    @ObservedObject var controller: CheckInController
    @FocusState private var focused: Bool

    static let barHeight: CGFloat = 50
    /// Space between the bar and the Sidetracked circle.
    static let gap: CGFloat = 8
    /// Clear space under the bar for tooltips and the glass's own soft shadow. Clicks there go through to whatever is behind.
    static let tipRoom: CGFloat = 56
    /// Clear space either side of the bar. The glass draws a soft shadow of its own; the window's edge used to cut it
    /// off in a straight line, which showed as a grey box around the bar.
    static let shadowRoom: CGFloat = 24

    var body: some View {
        let empty = controller.draft.trimmed.isEmpty
        // The AI's guess at what you moved onto, offered while the field is empty. Typing replaces it.
        let guess = empty ? controller.guess : nil
        // The Sidetracked circle takes its room from the bar, so both still fit the 380pt panel.
        let sideRoom = controller.isShowing ? Self.barHeight + Self.gap : 0
        VStack(spacing: 0) {
          HStack(spacing: Self.gap) {
            HStack(spacing: 8) {
                Image(systemName: guess != nil || controller.guessing ? "sparkles" : "plus.circle.fill")
                    .foregroundStyle(Tint.blue).font(.title3)
                    .frame(width: 20)
                if controller.listening {
                    // The voice, drawn as it comes in, with the words under it as they are recognized.
                    Waveform().frame(width: 130)
                    Text(empty ? "Listening…" : controller.draft)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .foregroundStyle(empty ? Color.secondary : Color.primary)
                    Spacer(minLength: 0)
                } else {
                    // The question on the first line, how to answer it under it, so the shortcut isn't the question.
                    VStack(alignment: .leading, spacing: 1) {
                        TextField(guess == nil ? placeholder : "", text: $controller.draft)
                            .textFieldStyle(.plain)
                            .focused($focused)
                            .onSubmit(start)
                            .onKeyPress(.tab) {
                                // Tab takes the AI's name for something new into the field to fix it.
                                guard empty, case .new(let name) = guess else { return .ignored }
                                controller.draft = name
                                return .handled
                            }
                            .overlay(alignment: .leading) {
                                if let guess { guessLine(guess).allowsHitTesting(false) }
                            }
                        Text(subtext)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                if !controller.isShowing {
                    RoundButton(icon: "text.badge.plus", tint: Tint.indigo, size: 30, help: "Later: add it to the list without switching") {
                        store.queue(controller.draft)
                        controller.draft = ""
                    }
                    .disabled(empty)
                    .opacity(empty ? 0.4 : 1)
                }
                // A guess swaps the mic for "no", so the AI's name has room. Holding the shortcut still talks.
                if guess != nil {
                    RoundButton(icon: "xmark", tint: Tint.gray, size: 30, help: "Not that: ask me instead") {
                        controller.guessDeclined = true
                    }
                } else {
                    TalkButton(controller: controller)
                }
                RoundButton(icon: guess == nil ? "arrow.up" : "checkmark", tint: Tint.blue, size: 30, filled: true,
                            help: sendHelp(guess), action: start)
                    .disabled(empty && guess == nil)
                    .opacity(empty && guess == nil ? 0.4 : 1)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(width: 380 - sideRoom, height: Self.barHeight)
            .background { BarGlass().shadow(color: .black.opacity(0.18), radius: 5, y: 2) }
            if controller.isShowing { sidetrackedButton }
          }
            ZStack(alignment: .top) {
                Color.clear
                if let hint = controller.voiceHint ?? listeningHint {
                    Text(hint)
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(.regularMaterial))
                        .padding(.top, 6)
                }
            }
            .frame(height: Self.tipRoom)
        }
        .padding(.horizontal, Self.shadowRoom)
        .tipLayer()
        .onChange(of: controller.focusTick) { focused = true }
    }

    /// Just the emoji, in a glass circle beside the bar: "Distracted?" Click for since when; right-click for its
    /// settings. Named from before the word Sidetracked meant moving on to other work.
    private var sidetrackedButton: some View {
        let on = controller.pickDistracted
        return Button { controller.pickDistracted.toggle() } label: {
            Text("🌀")
                .font(.system(size: 24))
                .frame(width: Self.barHeight, height: Self.barHeight)
                .background { CircleGlass(tint: on ? Tint.red : nil).shadow(color: .black.opacity(0.18), radius: 5, y: 2) }
                .contentShape(Circle())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .tip("Distracted? (⌘S)")
        .contextMenu {
            Button("Distracted settings…") { Windows.showSettings(page: .category(.distracted)) }
        }
    }

    /// Under the bar while the mic is open: what letting go does.
    private var listeningHint: String? {
        guard controller.listening else { return nil }
        if controller.held {
            return Prefs.holdToTalkSubmits ? "Let go to submit · esc to cancel" : "Let go to put it in the bar · esc to cancel"
        }
        return "Stops when you pause · esc to cancel"
    }

    /// The question: you moved onto something, what is it? Not "add a task", which reads as queueing it.
    private var placeholder: String {
        if controller.thinking { return "Working out what you meant…" }
        return store.current == nil ? "What are you working on?" : "Sidetracked? Onto what?"
    }

    /// The guess, in place of the question, with the task's name standing out. A new task's name takes the whole
    /// line ("Something new" moves to the subtext), so the AI's longer names still fit.
    private func guessLine(_ guess: CheckInController.Guess) -> some View {
        let (lead, name) = switch guess {
        case .back(let task): ("Back on ", task.name)
        case .new(let name): ("", name)
        }
        return (Text(lead).foregroundStyle(.secondary) + Text(name).fontWeight(.semibold) + Text("?").foregroundStyle(.secondary))
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func sendHelp(_ guess: CheckInController.Guess?) -> String {
        let parked = store.current.map { " \($0.name) goes on Up next" } ?? ""
        switch guess {
        case .back(let task): return "Yes, back on \(task.name) (↩).\(parked)"
        case .new: return "Yes, start it (↩).\(parked)"
        case nil: return "Start it now (↩).\(parked)"
        }
    }

    /// Under the question: how to answer it, then, once there's text, what Return will do.
    private var subtext: String {
        if controller.draft.trimmed.isEmpty {
            switch controller.guess {
            case .back: return "↩ yes · or type what it is"
            case .new: return "New task · ↩ yes · ⇥ edit"
            case nil: if controller.guessing { return "Reading your screen…" }
            }
            guard let key = Prefs.shortcut?.label else { return "Type it, or hold the mic to talk" }
            return "Tap \(key) to type · hold it to talk"
        }
        return store.current.map { "↩ switches to it · \($0.name) goes on Up next" } ?? "↩ starts it"
    }

    /// In a check-in the text answers it; otherwise it just starts a task.
    private func start() {
        if controller.draft.trimmed.isEmpty, controller.guess != nil { return controller.acceptGuess() }
        if controller.isShowing {
            controller.handle(.start(controller.draft))
        } else {
            controller.swap { store.start(controller.draft, at: store.place) }
            controller.draft = ""
        }
    }
}

/// The panel's own material, as a view: an `NSGlassEffectView` (SwiftUI's `glassEffect` picks up the backdrop and
/// goes dark over a light page; the panel's glass view stays light), rounded fully so it is a capsule or a circle.
@available(macOS 26, *)
private struct PanelGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let v = NSGlassEffectView()
        v.cornerRadius = NewTaskBar.barHeight / 2
        return v
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {}
}

/// A fill over the glass that follows the system appearance, the same way the text on it does. Bare glass takes its
/// shade from whatever is behind the panel, so a dark window behind it put dark text on a dark bar. With this,
/// text and surface are always opposites.
private extension Shape {
    func readableBacking() -> some View {
        fill(Color(nsColor: .windowBackgroundColor).opacity(0.78))
            .overlay(stroke(Color.primary.opacity(0.14), lineWidth: 0.75))
    }
}

/// The same glass as the panel in a capsule on macOS 26, the menu material before that.
private struct BarGlass: View {
    var body: some View {
        if #available(macOS 26, *) {
            ZStack {
                PanelGlass()
                Capsule().readableBacking()
            }
        } else {
            VisualEffect()
                .clipShape(Capsule())
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12)))
        }
    }
}

/// `BarGlass` as a circle, washed with `tint` when it's switched on.
private struct CircleGlass: View {
    var tint: Color? = nil

    var body: some View {
        ZStack {
            if #available(macOS 26, *) {
                PanelGlass()
                Circle().readableBacking()
            } else {
                VisualEffect().clipShape(Circle())
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.12)))
            }
            if let tint { Circle().fill(tint.opacity(0.4)) }
        }
    }
}

/// Push to talk, the same as the shortcut. A click goes to the field to type; hold it to speak, and letting go
/// sends what you said.
struct TalkButton: View {
    @ObservedObject var controller: CheckInController
    @State private var pressed = false
    @State private var hold: Task<Void, Never>?

    var body: some View {
        let on = controller.listening
        Image(systemName: on ? "mic.fill" : "mic")
            .font(.system(size: 30 * 0.42, weight: .semibold))
            .foregroundStyle(on ? Color.white : Tint.red)
            .frame(width: 30, height: 30)
            .background(Pane(shape: Circle(), tint: on ? Tint.red : nil))
            .background(Circle().fill(on ? Color.clear : Tint.red.opacity(0.14)))
            .scaleEffect(pressed ? 0.92 : 1)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !pressed else { return }
                    pressed = true
                    hold = Task {
                        try? await Task.sleep(for: .seconds(Prefs.holdDelay))
                        guard !Task.isCancelled else { return }
                        controller.beginHold()
                    }
                }
                .onEnded { _ in
                    pressed = false
                    hold?.cancel()
                    hold = nil
                    controller.endHold()
                })
            .tip("Click to type. Hold to talk, let go to submit")
    }
}
