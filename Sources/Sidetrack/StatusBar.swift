import AppKit
import Carbon.HIToolbox
import Combine
import notify
import SwiftUI

/// What the drop-down panel is showing.
@MainActor
final class PanelState: ObservableObject {
    enum Mode { case hidden, open }
    @Published var mode: Mode = .hidden
}

/// Borderless and non-activating: it can take the keyboard without pulling focus from the app you're in.
private final class SidetrackPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The menu bar item and the one panel that drops down from it, with the new-task bar hanging under it.
/// A check-in and the menu share that panel, so they are never both open: clicking the icon while a
/// check-in is up expands it into the full menu. The bar under the panel is the same in both.
@MainActor
final class StatusBar: NSObject {
    private let item: NSStatusItem
    private let panel: SidetrackPanel
    private let host: NSHostingView<PanelView>
    /// The name field, a separate window just under the panel.
    private let bar: SidetrackPanel
    private let barHost: NSHostingView<NewTaskBar>
    /// Sidetrack's own countdowns, shown on their own instead of the panel (`MiniBlock`).
    private let mini: SidetrackPanel
    private let miniHost: NSHostingView<MiniBlock>
    private let state = PanelState()
    private let checkIn = CheckInController.shared
    private var subscriptions: [AnyCancellable] = []
    private var keyMonitor: Any?
    private var clickMonitor: Any?

    private static let autosaveName = "SidetrackItem"
    /// So windows can fold the panel away when they open.
    private(set) static weak var shared: StatusBar?

    init(store: Store) {
        // New items go leftmost; on a crowded notched Mac that is under the front app's menus.
        // Ask for a spot near the right edge (points from the right) on first run. Cmd-drag still moves it.
        let positionKey = "NSStatusItem Preferred Position \(Self.autosaveName)"
        if UserDefaults.standard.object(forKey: positionKey) == nil {
            UserDefaults.standard.set(260.0, forKey: positionKey)
        }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.autosaveName
        panel = SidetrackPanel(contentRect: NSRect(x: 0, y: 0, width: 380, height: 200),
                               styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        host = NSHostingView(rootView: PanelView(state: state, checkIn: .shared, store: store))
        bar = SidetrackPanel(contentRect: NSRect(x: 0, y: 0, width: 380 + 2 * NewTaskBar.shadowRoom, height: NewTaskBar.barHeight + NewTaskBar.tipRoom),
                             styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        barHost = NSHostingView(rootView: NewTaskBar(store: store, controller: .shared))
        mini = SidetrackPanel(contentRect: NSRect(x: 0, y: 0, width: MiniBlock.width, height: 80),
                              styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        miniHost = NSHostingView(rootView: MiniBlock(controller: .shared))
        super.init()
        for p in [panel, bar, mini] {
            p.isOpaque = false
            p.backgroundColor = .clear
            // The bar's window is taller than its capsule (room for tooltips); a window shadow would be drawn as a
            // rectangle around all of it. The bar draws its own.
            p.hasShadow = p !== bar
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
        }
        // The bar draws its own glass capsule, leaving the strip under it clear for tooltips.
        bar.contentView = barHost
        StatusBar.shared = self

        // Liquid Glass behind the whole panel on macOS 26; the menu material before that (see PanelView).
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = PanelView.cornerRadius
            glass.contentView = host
            panel.contentView = glass
        } else {
            panel.contentView = host
        }
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = MiniBlock.cornerRadius
            glass.contentView = miniHost
            mini.contentView = glass
        } else {
            mini.contentView = miniHost
        }

        item.isVisible = true
        if let button = item.button {
            button.target = self
            button.action = #selector(iconClicked)
            button.imagePosition = .imageLeading
        }

        checkIn.onPresent = { [weak self] focus in self?.presentCheckIn(focus: focus) }
        checkIn.onDismiss = { [weak self] in self?.checkInClosed() }

        // objectWillChange fires before the change lands, so redraw on the next run loop turn.
        let changes = Publishers.Merge3(store.objectWillChange, checkIn.objectWillChange, state.objectWillChange)
        subscriptions.append(changes.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.refreshIcon()
            self?.relayout()
        })
        // The panel or the bar under it holding the keyboard both count.
        for window in [panel, bar] {
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { CheckInController.shared.hasKeys = true }
            }
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    CheckInController.shared.hasKeys = self.panel.isKeyWindow || self.bar.isKeyWindow
                }
            }
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel || event.window === self.bar else { return event }
                if self.checkIn.isShowing, self.checkIn.handleKey(event) { return nil }
                return event
            }
        }
        // A click in another app closes a panel you opened yourself, like a normal menu. A check-in that
        // popped up on its own stays until you answer it.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard Prefs.closeOnClickAway, let self, self.checkIn.item?.manual == true else { return }
                // Moving on is not taking it back: an answer in its last seconds goes through.
                if self.checkIn.pending != nil { self.checkIn.lockIn() } else { self.checkIn.close() }
            }
        }

        // `notifyutil -p com.theopenstudio.sidetrack.snapshot` opens the panel and saves
        // a picture of it to panel.png in the data folder, so the look can be checked without clicking.
        var token: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot", &token, .main) { _ in
            MainActor.assumeIsolated { StatusBar.shared?.snapshot() }
        }
        // `…snapshot.menu`: the same, saved to menu.png.
        var menuToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.menu", &menuToken, .main) { _ in
            MainActor.assumeIsolated { StatusBar.shared?.snapshot(menuOnly: true) }
        }

        // `…snapshot.sidetrack`: pops up "You seem distracted" as if the AI saw a feed, saves panel.png, and
        // closes it well before the countdown ends, so nothing is marked. The name is from before the rename.
        var sidetrackToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.sidetrack", &sidetrackToken, .main) { _ in
            MainActor.assumeIsolated {
                let store = Store.shared
                guard let place = store.place, !CheckInController.shared.isShowing else { return }
                let read = AIRead(verdict: "break", parked_id: nil, task_name: nil, doing: "Scrolling a social feed (test)", confidence: 0.9)
                CheckInController.shared.show(CheckIn(place: place, current: store.current, resume: nil, suggestion: "", read: read))
                StatusBar.shared?.snapshot()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { CheckInController.shared.close() }
            }
        }

        // `…snapshot.back`: pops up "Back to" the most recent task on Up next as if you'd gone back to its window,
        // saves panel.png, and closes it before the countdown switches anything.
        var backToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.back", &backToken, .main) { _ in
            MainActor.assumeIsolated {
                let store = Store.shared
                guard let place = store.place, let back = store.parked.first, !CheckInController.shared.isShowing else { return }
                CheckInController.shared.show(CheckIn(place: place, current: store.current, resume: back, suggestion: "",
                                                      read: nil, autoBack: true))
                StatusBar.shared?.snapshot()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { CheckInController.shared.close() }
            }
        }

        // `…snapshot.now`: the mini block after a task takes over, for the top task on Up next. Nothing is switched:
        // it saves panel.png and closes before the block goes away.
        var nowToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.now", &nowToken, .main) { _ in
            MainActor.assumeIsolated {
                let store = Store.shared
                guard let place = store.place, let next = store.parked.first, !CheckInController.shared.isShowing else { return }
                CheckInController.shared.show(CheckIn(place: place, current: nil, resume: nil, suggestion: "", read: nil,
                                                      nowOn: next))
                StatusBar.shared?.snapshot()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { CheckInController.shared.close() }
            }
        }

        // `…snapshot.guess`: a check-in whose AI read the screen as something new, so the bar offers
        // "Something new: …?". Saves panel.png and closes it again. Nothing happens unless it's accepted.
        var guessToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.guess", &guessToken, .main) { _ in
            MainActor.assumeIsolated {
                let store = Store.shared
                guard let place = store.place, !CheckInController.shared.isShowing else { return }
                let read = AIRead(verdict: "new", parked_id: nil, task_name: "Review the onboarding demo", doing: nil, confidence: 0.7)
                CheckInController.shared.show(CheckIn(place: place, current: store.current, resume: nil,
                                                      suggestion: "Review the onboarding demo", read: read))
                StatusBar.shared?.snapshot()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { CheckInController.shared.close() }
            }
        }

        // `…probe.page`: logs the page every running Electron app shows. Asks for Accessibility first.
        var pageToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.probe.page", &pageToken, .main) { _ in
            MainActor.assumeIsolated { PageInfo.probe() }
        }

        // `…snapshot.settings`: opens Settings and saves it to settings.png. This one does bring Sidetrack forward.
        // The `snapshotSettingsPage` default (a category, like "distracted") picks the page. Settings closes again
        // afterwards unless it was already open.
        var settingsToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.settings", &settingsToken, .main) { _ in
            MainActor.assumeIsolated {
                let wasOpen = Windows.settingsOpen
                let page = UserDefaults.standard.string(forKey: "snapshotSettingsPage").flatMap(HelpCategory.init(rawValue:))
                Windows.showSettings(page: page.map { .category($0) })
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    guard let frame = Windows.settingsFrame else { return }
                    let url = Paths.dataDir.appendingPathComponent("settings.png")
                    Task {
                        try? await Capture.snapshotPNG(of: frame, to: url)
                        Log.write("settings snapshot saved")
                        if !wasOpen { Windows.closeSettings() }
                    }
                }
            }
        }

        refreshIcon()
        // A zero-height frame means macOS had no room for the item and dropped it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            Log.write("menu bar item at \(self?.item.button?.window?.frame ?? .zero)")
        }
    }

    private func snapshot(menuOnly: Bool = false) {
        // Never take the keyboard: whatever you're typing elsewhere would land in the panel.
        let opened = !checkIn.isShowing
        if opened { checkIn.openManual(focus: false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            let shown = self.mini.isVisible ? self.mini.frame
                : self.bar.isVisible ? self.panel.frame.union(self.bar.frame) : self.panel.frame
            let area = shown.insetBy(dx: -30, dy: -30)
            let url = Paths.dataDir.appendingPathComponent(menuOnly ? "menu.png" : "panel.png")
            Task {
                do {
                    try await Capture.snapshotPNG(of: area, to: url)
                    // And the Dock tile as drawn, wherever the Dock is.
                    if let tile = NSApp.dockTile.contentView {
                        tile.frame = NSRect(x: 0, y: 0, width: 128, height: 128)
                        if let rep = tile.bitmapImageRepForCachingDisplay(in: tile.bounds) {
                            tile.cacheDisplay(in: tile.bounds, to: rep)
                            try rep.representation(using: .png, properties: [:])?
                                .write(to: Paths.dataDir.appendingPathComponent("dock.png"))
                        }
                    }
                    Log.write("snapshot saved")
                    // Put things back: close the check-in it opened.
                    if opened { self.checkIn.close() }
                } catch {
                    Log.write("snapshot failed: \(error.localizedDescription), area \(area)")
                }
            }
        }
    }

    // MARK: Showing and hiding

    /// One panel: the icon opens it as a check-in you start yourself ("what are you on now?"), and a
    /// check-in that popped up on its own is the same panel, so the icon then does what esc does: take back
    /// a countdown, stop listening, or else close it.
    @objc private func iconClicked() {
        if let item = checkIn.item {
            if item.manual {
                checkIn.close()
            } else {
                checkIn.escape()
            }
        } else {
            checkIn.openManual(focus: true)
        }
    }

    /// Where the menu bar icon is, so the tutorial's card can sit beside the panel that hangs from it.
    var iconFrame: NSRect? { item.button?.window?.frame }

    /// The panel and the bar under it, while they're up.
    var panelArea: NSRect? {
        guard panel.isVisible else { return nil }
        return bar.isVisible ? panel.frame.union(bar.frame) : panel.frame
    }

    /// Folds the panel away when another window opens. A check-in waiting for an answer stays.
    func hide() {
        guard checkIn.item?.manual == true else { return }
        if checkIn.pending != nil { checkIn.lockIn() } else { checkIn.close() }
    }

    private func presentCheckIn(focus: Bool) {
        state.mode = .open
        show(focus: focus)
    }

    private func checkInClosed() {
        state.mode = .hidden
        panel.orderOut(nil); bar.orderOut(nil); mini.orderOut(nil)
    }

    private func show(focus: Bool) {
        relayout()
        guard !checkIn.showsMini else { return }
        panel.orderFrontRegardless()
        // The keyboard goes to the name field under the panel, so typing starts right away.
        if focus { bar.makeKeyAndOrderFront(nil) }
    }

    /// Sizes the panel to its content and hangs it under the icon, top edge fixed.
    private func relayout() {
        guard state.mode != .hidden else { return }
        let iconFrame = item.button?.window?.frame ?? .zero
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let top = area.maxY - 6
        func left(_ width: CGFloat) -> CGFloat {
            let x = iconFrame.height > 0 ? iconFrame.midX - width / 2 : area.maxX - width - 12
            return min(max(x, area.minX + 8), area.maxX - width - 8)
        }
        // A countdown is the mini block alone; clicking it open (or it ending) brings the panel back or closes it.
        if checkIn.showsMini {
            panel.orderOut(nil); bar.orderOut(nil)
            let size = miniHost.fittingSize
            mini.setFrame(NSRect(x: left(size.width), y: top - size.height, width: size.width, height: size.height), display: true)
            mini.orderFrontRegardless()
            mini.invalidateShadow()
            return
        }
        mini.orderOut(nil)
        let size = host.fittingSize
        let x = left(size.width)
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        // The name field sits just under the panel, for a check-in and for the menu alike.
        let barSize = NSSize(width: 380 + 2 * NewTaskBar.shadowRoom, height: NewTaskBar.barHeight + NewTaskBar.tipRoom)
        bar.setFrame(NSRect(x: x - NewTaskBar.shadowRoom, y: top - size.height - 10 - barSize.height, width: barSize.width, height: barSize.height),
                     display: true)
        bar.orderFrontRegardless()
        bar.invalidateShadow()
    }

    private func refreshIcon() {
        let store = Store.shared
        guard let button = item.button else { return }
        let symbol = store.isAsleep ? "moon.zzz"
            : store.current != nil && store.idle ? "pause.circle" : "scope"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Sidetrack")
        image?.isTemplate = true
        button.image = image
        // The icon, plus whatever Settings turns on. A notched MacBook has little room right of the notch, and
        // macOS silently drops an item that doesn't fit, so the name is off by default and cut short.
        if store.isAsleep {
            button.title = ""
            button.toolTip = "Sleeping \(store.sleepText). Click to wake it"
        } else if let current = store.current {
            var parts: [String] = []
            if Prefs.menuBarTask {
                let n = max(Prefs.menuBarTaskChars, 4)
                parts.append(current.name.count > n ? String(current.name.prefix(n - 1)) + "…" : current.name)
            }
            if Prefs.menuBarTime { parts.append(store.timeToday(current.id).hm) }
            if Prefs.menuBarJumped, !store.parked.isEmpty { parts.append("+\(store.parked.count)") }
            button.title = parts.isEmpty ? "" : " " + parts.joined(separator: " · ")
            button.toolTip = current.name
        } else {
            button.title = store.parked.isEmpty ? "" : " \(store.parked.count)"
            button.toolTip = store.parked.isEmpty ? "Sidetrack" : "\(store.parked.count) jumped from"
        }
    }
}

/// The panel's content: the check-in when one is open, the menu when you clicked the icon, or both.
struct PanelView: View {
    @ObservedObject var state: PanelState
    @ObservedObject var checkIn: CheckInController
    @ObservedObject var store: Store

    var body: some View {
        VStack(spacing: 0) {
            if checkIn.isShowing {
                if store.isAsleep { SleepBanner(store: store) }
                CheckInView(controller: checkIn)
                MenuView(store: store, shownAbove: shownInCheckIn)
            }
        }
        .frame(width: 380)
        .tipLayer()
        .background {
            if #unavailable(macOS 26) { VisualEffect() }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            if #unavailable(macOS 26) {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.12))
            }
        }
    }

    static let cornerRadius: CGFloat = 22

    /// Tasks the check-in lists, so the menu below it doesn't list them again.
    private var shownInCheckIn: Set<UUID> {
        guard let item = checkIn.item else { return [] }
        var ids = Set(item.shownOthers.map(\.id))
        if let r = item.resume { ids.insert(r.id) }
        return ids
    }
}

/// The translucent material system menus use.
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .menu
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
