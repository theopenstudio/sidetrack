import AppKit
import Combine
import SwiftUI

/// The tutorial: a card beside the real panel that walks you through using it, one click at a time. A first-day
/// user has nothing tracked, so the panel runs on sample tasks meanwhile (`Store.beginPractice`); your own are
/// set aside untouched and come back when it ends.
@MainActor
final class Tutorial: ObservableObject {
    static let shared = Tutorial()

    enum Step: Int, CaseIterable {
        case practice, panel, jump, back, still, ignore, queue, later, todo, auto, distracted, done, ai

        /// Its entry in the help catalog, `tutorial.<step>`.
        var help: String { "tutorial.\(self)" }
    }

    /// nil: not running.
    @Published private(set) var step: Step?
    /// The step's action happened; the card says so for a moment before moving on.
    @Published private(set) var landed = false

    private var window: CoachWindow?
    private var host: NSHostingView<CoachCard>?
    private var subscriptions: [AnyCancellable] = []
    /// Today's Distracted seconds and finished tasks when the step opened, to see the click land.
    private var distractedAtStep: TimeInterval = 0
    private var doneAtStep = 0
    private var droppedAtStep = 0

    var isRunning: Bool { step != nil }

    func start() {
        Log.write("tutorial start")
        landed = false
        go(.practice)
        observe()
        showWindow()
    }

    func next() {
        guard let step else { return }
        switch step {
        case .practice:
            Store.shared.beginPractice(Self.sample())
            Todoist.shared.sample = Self.todos
            openPanel()
            go(.panel)
        case .ai:
            finish(setUpAI: false)
        default:
            if let following = Step(rawValue: step.rawValue + 1) { go(following) }
        }
    }

    /// Ends it, puts your own tasks back, and folds the panel away.
    func finish(setUpAI: Bool) {
        Log.write("tutorial finished at step \(step?.rawValue ?? -1)")
        if step == .ai, !setUpAI, !AIClient.shared.isReady {
            UserDefaults.standard.set(Date(), forKey: "introDeclinedAIAt")
        }
        step = nil
        subscriptions.removeAll()
        CheckInController.shared.close()
        Store.shared.endPractice()
        Todoist.shared.sample = nil
        window?.orderOut(nil)
        if setUpAI { Windows.showSettings(page: .category(.ai)) }
    }

    /// The panel, the way clicking the menu bar icon opens it.
    func openPanel(typing: Bool = false) {
        if CheckInController.shared.isShowing {
            if typing { CheckInController.shared.focusField(); CheckInController.shared.onPresent?(true) }
        } else {
            CheckInController.shared.openManual(focus: typing)
        }
    }

    /// Pops up "Back to" the top of Up next, the check-in you'd get going back to its window.
    func showBackCountdown() {
        let store = Store.shared
        guard let back = store.parked.first else { return }
        CheckInController.shared.close()
        let place = store.place ?? Place(bundleID: "unknown", appName: "Your Mac", title: "")
        CheckInController.shared.show(CheckIn(place: place, current: store.current, resume: back, suggestion: "",
                                              read: nil, autoBack: true))
    }

    /// Does the step's click for you: "Do it for me", and the snapshot hook. Answers through the open panel, the
    /// way your click would, so the panel updates the same way.
    func auto() {
        let store = Store.shared, panel = CheckInController.shared
        let answer = { (action: CheckInAction, otherwise: () -> Void) in
            if panel.isShowing { panel.handle(action) } else { otherwise() }
        }
        switch step {
        case .practice, .panel, .auto: next()
        case .jump: answer(.start(Self.detour)) { store.start(Self.detour, at: store.place) }
        case .back:
            guard let p = store.parked.first(where: { $0.name == Self.pricing }) else { return }
            answer(.resume(p.id, bringForward: false)) { store.resume(p.id, bringForward: false) }
        case .still:
            guard let current = store.current, let place = store.place else { return }
            answer(.same(wholeApp: false)) { store.attach(place, to: current.id) }
        case .ignore:
            guard let current = store.current, let place = store.place else { return }
            answer(.ignoreForNow) { store.ignoreForNow(place.scope, task: current.id) }
        case .queue:
            guard let t = store.parked.first(where: { $0.name == Self.budget }) ?? store.parked.last else { return }
            panel.completeQueued(t.id)
        case .later:
            guard let t = store.parked.first(where: { $0.name == Self.lisbon }) ?? store.parked.last else { return }
            panel.later(t.id)
        case .todo:
            guard let todo = Self.todos.first(where: { !store.linked.contains(.todoist($0.id)) }) else { return }
            panel.queue(todo)
        case .distracted:
            let since = Date().addingTimeInterval(-12 * 60)
            answer(.distracted(since: since)) { store.distracted(since: since) }
        case .done:
            answer(store.parked.first.map { .finishAndReturn($0.id) } ?? .finish) { store.finishAndReturn() }
        case .ai: finish(setUpAI: false)
        case nil: break
        }
    }

    /// For checking the look: start it, or do the step, then save tutorial.png of the card and the panel.
    func snapshotStep() {
        if step == nil { start() } else { auto() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let card = self?.window?.frame else { return }
            let area = card.union(StatusBar.shared?.panelArea ?? card).insetBy(dx: -20, dy: -20)
            let url = Paths.dataDir.appendingPathComponent("tutorial.png")
            Task {
                do {
                    try await Capture.snapshotPNG(of: area, to: url)
                    Log.write("tutorial.png saved")
                } catch {
                    Log.write("tutorial.png failed: \(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: Sample tasks

    static let pricing = "Pricing page draft"
    static let budget = "Q3 budget email"
    static let lisbon = "Book flights to Lisbon"
    /// The detour: something that really pulls you away for a while.
    static let detour = "Fix the checkout bug"

    /// What the panel shows during the tutorial: a task on the go, two things jumped away from, a normal morning.
    static func sample(now: Date = Date()) -> Snapshot {
        var s = Snapshot()
        s.day = now.dayKey
        var pricing = FocusTask(name: Self.pricing)
        pricing.status = .active
        pricing.note = "Pricing table, second column"
        var budget = FocusTask(name: Self.budget)
        budget.parkedAt = now.addingTimeInterval(-50 * 60)
        budget.note = "Waiting on the numbers from finance"
        var lisbon = FocusTask(name: Self.lisbon)
        lisbon.parkedAt = now.addingTimeInterval(-2 * 3600)
        lisbon.note = "Comparing TAP and United"
        var deck = FocusTask(name: "Investor update deck")
        deck.status = .done
        deck.completedAt = now.addingTimeInterval(-3 * 3600)
        s.tasks = [pricing, budget, lisbon, deck]
        s.currentID = pricing.id
        s.sessions = [
            Session(taskID: deck.id, start: now.addingTimeInterval(-4 * 3600), end: now.addingTimeInterval(-3 * 3600)),
            Session(taskID: lisbon.id, start: now.addingTimeInterval(-3 * 3600 + 300), end: now.addingTimeInterval(-2 * 3600)),
            Session(taskID: budget.id, start: now.addingTimeInterval(-2 * 3600 + 120), end: now.addingTimeInterval(-50 * 60)),
            Session(taskID: pricing.id, start: now.addingTimeInterval(-48 * 60)),
        ]
        s.jumps = [
            Jump(at: now.addingTimeInterval(-3 * 3600), from: deck.id, to: nil, kind: .done),
            Jump(at: now.addingTimeInterval(-2 * 3600), from: lisbon.id, to: budget.id, kind: .new),
            Jump(at: now.addingTimeInterval(-50 * 60), from: budget.id, to: pricing.id, kind: .new),
        ]
        return s
    }

    /// What the to-do drawer shows during the tutorial, connected to Todoist or not.
    static let todos = [
        TodoItem(id: "sample-passport", name: "Renew passport", detail: "Personal", overdue: false),
        TodoItem(id: "sample-dentist", name: "Call the dentist", detail: "overdue", overdue: true),
        TodoItem(id: "sample-invoice", name: "Send the Acme invoice", detail: "Work", overdue: false),
    ]

    // MARK: Moving between steps

    private func go(_ s: Step) {
        landed = false
        let store = Store.shared
        distractedAtStep = store.distractedToday
        doneAtStep = store.doneToday.count
        droppedAtStep = store.s.tasks.filter { $0.status == .dropped }.count
        // The drawer may have been tucked away; this step is about it.
        if s == .todo { UserDefaults.standard.set(true, forKey: "todoDrawerOpen") }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { step = s }
        Log.write("tutorial step \(s.rawValue)")
        DispatchQueue.main.async { [weak self] in self?.relayout() }
    }

    /// The steps where you click something move on by themselves once the click lands in the store.
    private func evaluate() {
        guard let step, !landed else { return relayout() }
        let store = Store.shared
        let did: Bool
        switch step {
        case .jump: did = store.current.map { $0.name != Self.pricing } ?? false && store.parked.contains { $0.name == Self.pricing }
        case .back: did = store.current?.name == Self.pricing && store.parked.count >= 3
        case .still: did = store.place.map { store.current?.owns($0) == true } ?? false
        case .ignore: did = store.current?.ignoredApps?.isEmpty == false || !store.s.ignoredBundles.isEmpty
        case .queue: did = store.doneToday.count > doneAtStep && store.current != nil
        case .later: did = store.s.tasks.filter { $0.status == .dropped }.count > droppedAtStep
        case .todo: did = store.parked.contains { $0.link != nil }
        case .distracted: did = store.distractedToday > distractedAtStep
        case .done: did = store.doneToday.count > doneAtStep
        default: did = false
        }
        if did {
            withAnimation(.spring) { landed = true }
            // Show the panel as it is now: an answer closes it, and one left open still shows the old question.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                CheckInController.shared.close()
                CheckInController.shared.openManual(focus: false)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, self.step == step else { return }
                self.next()
            }
        }
        relayout()
    }

    private func observe() {
        subscriptions.removeAll()
        let changes = Publishers.Merge(Store.shared.objectWillChange, CheckInController.shared.objectWillChange)
        subscriptions.append(changes.receive(on: RunLoop.main).sink { [weak self] _ in self?.evaluate() })
    }

    // MARK: The card's window

    private func showWindow() {
        if window == nil {
            let w = CoachWindow(contentRect: NSRect(x: 0, y: 0, width: CoachCard.width, height: 200),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = true
            w.level = .statusBar
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.hidesOnDeactivate = false
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: CoachCard(tutorial: self, store: .shared, checkIn: .shared))
            if #available(macOS 26, *) {
                let glass = NSGlassEffectView()
                glass.cornerRadius = PanelView.cornerRadius
                glass.contentView = host
                w.contentView = glass
            } else {
                w.contentView = host
            }
            self.host = host
            window = w
        }
        relayout()
        window?.orderFrontRegardless()
    }

    /// Sized to the card, top edge under the menu bar, just left of where the panel hangs from the icon.
    private func relayout() {
        guard step != nil, let window, let host else { return }
        let size = host.fittingSize
        guard let screen = NSScreen.main else { return }
        let area = screen.visibleFrame
        let icon = StatusBar.shared?.iconFrame ?? .zero
        let panelLeft = icon.height > 0 ? icon.midX - 190 : area.maxX - 392
        let x = max(area.minX + 8, panelLeft - 16 - size.width)
        let top = area.maxY - 6
        window.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        window.invalidateShadow()
    }
}

/// Borderless and non-activating, like the panel: its buttons work without pulling focus from your app.
private final class CoachWindow: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The card: where you are, the catalog's explanation, and what to click in the real panel.
struct CoachCard: View {
    @ObservedObject var tutorial: Tutorial
    @ObservedObject var store: Store
    @ObservedObject var checkIn: CheckInController

    static let width: CGFloat = 330

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let step = tutorial.step {
                header(step)
                Text(Help.entry(step.help)?.title ?? "").font(.title3.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                CatalogText(id: step.help).font(.callout).foregroundStyle(.secondary)
                if step == .ai { TierTable() }
                if let todo = instruction(step) {
                    Label(todo, systemImage: tutorial.landed ? "checkmark.circle.fill" : "hand.point.right.fill")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(tutorial.landed ? Tint.green : Tint.blue)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
                actions(step)
            }
        }
        .padding(18)
        .frame(width: Self.width, alignment: .leading)
        .background {
            if #unavailable(macOS 26) { VisualEffect() }
        }
        .clipShape(RoundedRectangle(cornerRadius: PanelView.cornerRadius, style: .continuous))
        .overlay {
            if #unavailable(macOS 26) {
                RoundedRectangle(cornerRadius: PanelView.cornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.12))
            }
        }
        .animation(.spring(response: 0.35), value: tutorial.landed)
    }

    private func header(_ step: Tutorial.Step) -> some View {
        HStack(spacing: 5) {
            ForEach(Tutorial.Step.allCases, id: \.self) { s in
                Capsule()
                    .fill(s.rawValue <= step.rawValue ? Tint.blue : Color.primary.opacity(0.15))
                    .frame(width: s == step ? 16 : 6, height: 6)
            }
            Spacer()
            Button(step == .practice ? "Not now" : "End tutorial") { tutorial.finish(setUpAI: false) }
                .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
        }
        .animation(.spring(response: 0.3), value: step)
    }

    /// What to click, in the panel next door. Once it's done, what happened.
    private func instruction(_ step: Tutorial.Step) -> String? {
        if tutorial.landed {
            switch step {
            case .jump: return "\(Tutorial.pricing) is on Up next, at the second column."
            case .back: return "Back on it. The bug waits on Up next."
            case .still: return "This window belongs to \(store.current?.name ?? "your task") now."
            case .ignore: return "No more questions about \(store.place?.scopeName ?? "this app") while you're on this task."
            case .queue: return "Checked off, and you never left your task."
            case .later: return "Off Up next. With Todoist connected, it's waiting in your Inbox."
            case .todo: return "It's at the end of Up next."
            case .distracted: return "Taken off your task, and counted as Distracted."
            case .done: return "Done. The next one came up."
            default: return nil
            }
        }
        if !checkIn.isShowing, step != .practice, step != .ai { return "The panel closed. Open it to keep going." }
        switch step {
        case .panel: return "Have a look at the panel on the right."
        case .jump: return "Type \"\(Tutorial.detour)\" in the bar, then Return"
        case .back: return "Click \(Tutorial.pricing) in Up next"
        case .still: return "Click \(store.current?.name ?? "your task") in the gray box"
        case .ignore: return "Click Ignore under the app icon, then \"While on\""
        case .queue: return "Hover \(Tutorial.budget) in Up next, click its check"
        case .later: return "Hover \(Tutorial.lisbon), click Later"
        case .todo: return "Click a to-do under \"Add from your to-do list\""
        case .auto: return "Press Show me, then let it run or press esc"
        case .distracted: return "Click the 🌀 beside the bar, pick a time"
        case .done: return "Click the circle beside your task"
        default: return nil
        }
    }

    @ViewBuilder
    private func actions(_ step: Tutorial.Step) -> some View {
        HStack(spacing: 8) {
            switch step {
            case .practice:
                BigButton(title: "Start", small: true) { tutorial.next() }
            case .panel:
                BigButton(title: "Next", small: true) { tutorial.next() }
            case .auto:
                BigButton(title: "Show me", filled: false, small: true) { tutorial.showBackCountdown() }
                BigButton(title: "Next", small: true) { tutorial.next() }
            case .ai:
                if AIClient.shared.isReady {
                    BigButton(title: "Done", small: true) { tutorial.finish(setUpAI: false) }
                } else {
                    BigButton(title: "Not now", filled: false, small: true) { tutorial.finish(setUpAI: false) }
                    BigButton(title: "Set up AI", small: true) { tutorial.finish(setUpAI: true) }
                }
            default:
                if !checkIn.isShowing {
                    BigButton(title: "Open the panel", small: true) { tutorial.openPanel(typing: step == .jump) }
                } else if step == .jump {
                    BigButton(title: "Put the cursor there", filled: false, small: true) { tutorial.openPanel(typing: true) }
                }
                if !tutorial.landed {
                    Spacer()
                    Button("Do it for me") { tutorial.auto() }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 2)
    }
}

private struct TierTable: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Help.tiers, id: \.job) { row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.job).font(.caption.weight(.semibold))
                    Text("Free: \(row.free)").font(.caption).foregroundStyle(.secondary)
                    Text("AI: \(row.ai)").font(.caption).foregroundStyle(Tint.purple)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
    }
}
