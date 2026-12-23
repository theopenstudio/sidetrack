import Carbon.HIToolbox
import notify
import ScreenCaptureKit
import SwiftUI

@main
struct SidetrackApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    // The menu bar item and windows are AppKit, owned by AppDelegate. SwiftUI needs at least one scene.
    var body: some Scene {
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var watcher: Watcher?
    private var statusBar: StatusBar?
    private var dockTile: DockTile?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.trim()
        Log.write("launch, screen access \(Capture.hasPermission ? "on" : "off")")
        // The preflight check can disagree with what ScreenCaptureKit actually allows. Log the real answer.
        Task {
            do {
                let content = try await SCShareableContent.current
                Log.write("screen capture ok, \(content.windows.count) windows visible")
            } catch {
                Log.write("screen capture denied: \(error.localizedDescription)")
            }
        }
        statusBar = StatusBar(store: .shared)
        // Sets the activation policy from the "Show in the Dock" setting. Info.plist starts us as LSUIElement.
        dockTile = DockTile(store: .shared)
        // The shortcut (⌥⇧Space unless changed in Settings) from anywhere. Tap: open the panel to type. Hold: talk,
        // and letting go sends it.
        HotKey.shared.onDown = { CheckInController.shared.hotKeyDown() }
        HotKey.shared.onUp = { CheckInController.shared.hotKeyUp() }
        HotKey.shared.onEscape = { CheckInController.shared.escape() }
        HotKey.shared.apply()
        // `notifyutil -p com.theopenstudio.sidetrack.hotkey.down` / `.up` press and release the shortcut without a keyboard.
        var downToken: Int32 = 0, upToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.hotkey.down", &downToken, .main) { _ in
            MainActor.assumeIsolated { CheckInController.shared.hotKeyDown() }
        }
        notify_register_dispatch("com.theopenstudio.sidetrack.hotkey.up", &upToken, .main) { _ in
            MainActor.assumeIsolated { CheckInController.shared.hotKeyUp() }
        }
        // `notifyutil -p com.theopenstudio.sidetrack.snapshot.onboarding` / `.snapshot.tutorial`: open it, or move a step on,
        // and save onboarding.png / tutorial.png. Past the last step it closes.
        var onboardingToken: Int32 = 0, tutorialToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.onboarding", &onboardingToken, .main) { _ in
            MainActor.assumeIsolated { Onboarding.shared.snapshotStep() }
        }
        // `…snapshot.onboarding.here`: the page as it is right now, to catch an animation partway.
        var hereToken: Int32 = 0
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.onboarding.here", &hereToken, .main) { _ in
            MainActor.assumeIsolated { Onboarding.shared.snapshotHere() }
        }
        notify_register_dispatch("com.theopenstudio.sidetrack.snapshot.tutorial", &tutorialToken, .main) { _ in
            MainActor.assumeIsolated { Tutorial.shared.snapshotStep() }
        }
        let watcher = Watcher(store: .shared, ai: .shared, checkIn: .shared)
        watcher.start()
        self.watcher = watcher
        if !Prefs.onboarded { Onboarding.shared.start() }
    }

    /// Opening the app again (Finder, Spotlight, `open`) shows the dashboard, in case the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Windows.showDashboard()
        return true
    }

    /// Right-click on the Dock icon: what you're on, the quick actions, and the tasks you jumped from.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let store = Store.shared
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let current = store.current {
            menu.addItem(.header("\(current.name), \(store.timeToday(current.id).hm)"))
            menu.addItem(ActionItem("Done") { CheckInController.shared.finishCurrent() })
        } else {
            menu.addItem(.header("Not tracking anything"))
        }
        let parked = store.parked
        if !parked.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.header("Go back to"))
            for task in parked {
                menu.addItem(ActionItem(task.name) { CheckInController.shared.swap { store.resume(task.id, bringForward: true) } })
            }
        }
        menu.addItem(.separator())
        if store.isAsleep {
            menu.addItem(ActionItem("Wake up (sleeping \(store.sleepText))") { store.wake() })
        } else {
            let lengths = NSMenu()
            for length in SleepLength.allCases {
                lengths.addItem(ActionItem(length.label) {
                    store.sleep(length)
                    CheckInController.shared.close()
                })
            }
            let sleep = NSMenuItem(title: "Sleep", action: nil, keyEquivalent: "")
            sleep.submenu = lengths
            menu.addItem(sleep)
        }
        menu.addItem(ActionItem("Dashboard") { Windows.showDashboard() })
        menu.addItem(ActionItem("Settings") { Windows.showSettings() })
        return menu
    }

    func applicationWillTerminate(_ notification: Notification) {
        Store.shared.quit()
    }
}

/// A menu item that runs a closure, so menus don't need a selector per action.
private final class ActionItem: NSMenuItem {
    private let run: @MainActor () -> Void

    init(_ title: String, run: @escaping @MainActor () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { MainActor.assumeIsolated { run() } }
}

private extension NSMenuItem {
    /// A greyed-out label line.
    static func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}
