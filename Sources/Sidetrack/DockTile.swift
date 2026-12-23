import AppKit
import Combine

/// The optional Dock icon: the app icon with today's time on the current task, and the jumped-from count as a badge.
@MainActor
final class DockTile {
    static let defaultsKey = "showInDock"
    /// So Settings can apply the toggle right away.
    private(set) static weak var shared: DockTile?

    static var isShown: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }

    private let store: Store
    private let view = DockTileView()
    private var subscription: AnyCancellable?
    private var timer: Timer?

    init(store: Store) {
        self.store = store
        DockTile.shared = self
        // objectWillChange fires before the change lands, so redraw on the next run loop turn.
        subscription = store.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }
        // Keeps the minutes ticking even if nothing else in the store changes.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        apply()
    }

    /// Shows or hides the Dock icon to match the setting.
    func apply() {
        let shown = Self.isShown
        let policy: NSApplication.ActivationPolicy = shown ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            // Changing the policy can drop Sidetrack's windows behind other apps. Bring them back.
            let open = NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
            if !open.isEmpty {
                DispatchQueue.main.async {
                    NSApp.activate(ignoringOtherApps: true)
                    open.forEach { $0.makeKeyAndOrderFront(nil) }
                }
            }
        }
        if shown {
            NSApp.dockTile.contentView = view
            refresh()
        } else {
            NSApp.dockTile.contentView = nil
            NSApp.dockTile.badgeLabel = nil
        }
    }

    private func refresh() {
        guard Self.isShown else { return }
        if let current = store.current {
            view.label = store.idle ? .onBreak : .time(store.timeToday(current.id).hm)
        } else {
            view.label = nil
        }
        let count = store.parked.count
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        NSApp.dockTile.display()
    }
}

/// Draws the app icon filling the tile, with a capsule along the bottom.
private final class DockTileView: NSView {
    enum Label: Equatable {
        case time(String)
        case onBreak
    }

    var label: Label?

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage?.draw(in: bounds)
        guard let label else { return }

        let text: String
        let fill: NSColor
        switch label {
        case .time(let t):
            text = t
            fill = NSColor.black.withAlphaComponent(0.72)
        case .onBreak:
            text = "Break"
            fill = NSColor(calibratedRed: 0.95, green: 0.55, blue: 0.15, alpha: 0.95)
        }

        // Sized to the tile, so it scales with the Dock. Big enough to read at a normal Dock size.
        let font = NSFont.systemFont(ofSize: bounds.height * 0.2, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let size = (text as NSString).size(withAttributes: attributes)
        let height = bounds.height * 0.3
        let width = min(size.width + height * 0.8, bounds.width * 0.96)
        let capsule = NSRect(x: bounds.midX - width / 2, y: bounds.height * 0.03, width: width, height: height)

        fill.setFill()
        NSBezierPath(roundedRect: capsule, xRadius: height / 2, yRadius: height / 2).fill()
        let origin = NSPoint(x: capsule.midX - size.width / 2, y: capsule.midY - size.height / 2)
        (text as NSString).draw(at: origin, withAttributes: attributes)
    }
}
