import AppKit
import ScreenCaptureKit
import SwiftUI

/// The window that opens the first time: the idea (attention jumps; Sidetrack keeps the trail), how it works,
/// the permissions it needs and why, and the shortcut.
/// It ends by offering the tutorial (`Tutorial`), which is a separate thing that can be replayed on its own.
@MainActor
final class Onboarding: ObservableObject {
    static let shared = Onboarding()

    enum Page: Int, CaseIterable {
        case welcome, trail, how, learns, permissions, shortcut, ready
    }

    @Published private(set) var page: Page = .welcome
    /// Which way the last move went, so the pages slide the right way.
    @Published private(set) var forward = true
    @Published private(set) var screenAccess = Capture.hasPermission
    @Published private(set) var accessibility = PageInfo.isTrusted

    private var window: NSWindow?
    private var poll: Timer?

    /// Survives the relaunch macOS asks for after granting Screen Recording, so onboarding opens where it was.
    private static let pageKey = "onboardingPage"

    var isOpen: Bool { window?.isVisible ?? false }

    /// First run resumes a page saved before a relaunch; showing it again from Settings starts over.
    func start(again: Bool = false) {
        let saved = again ? nil : (UserDefaults.standard.object(forKey: Self.pageKey) as? Int).flatMap(Page.init)
        Log.write("onboarding start" + (saved.map { " at page \($0.rawValue)" } ?? ""))
        page = saved ?? .welcome
        forward = true
        watchPermissions()
        if window == nil {
            let w = ShowcaseWindow.make(size: NSSize(width: 640, height: 500), view: OnboardingView(model: self))
            w.delegate = closer
            window = w
        }
        StatusBar.shared?.hide()
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func next() {
        guard let following = Page(rawValue: page.rawValue + 1) else { return finish(tutorial: false) }
        move(to: following, forward: true)
    }

    func back() {
        guard let previous = Page(rawValue: page.rawValue - 1) else { return }
        move(to: previous, forward: false)
    }

    func allowScreen() {
        Capture.request()
        Capture.openPrivacySettings()
    }

    func allowAccessibility() {
        PageInfo.request()
        PageInfo.openPrivacySettings()
    }

    /// Done, straight into the tutorial or not. Closing the window counts as done too; Settings can show it again.
    func finish(tutorial: Bool) {
        Log.write("onboarding finished" + (tutorial ? ", to the tutorial" : ""))
        Prefs.onboarded = true
        UserDefaults.standard.removeObject(forKey: Self.pageKey)
        poll?.invalidate()
        poll = nil
        window?.delegate = nil
        window?.close()
        window?.delegate = closer
        if tutorial { Tutorial.shared.start() }
    }

    /// For checking an animation partway: save onboarding.png of the page as it is now.
    func snapshotHere() { ShowcaseWindow.snapshot(window, to: "onboarding.png", after: 0) }

    /// For checking the look: open it, or move a page on, then save onboarding.png.
    func snapshotStep() {
        if !isOpen { start(again: true) } else if page == .ready { return finish(tutorial: false) } else { next() }
        ShowcaseWindow.snapshot(window, to: "onboarding.png", after: 1.0)
    }

    private func move(to p: Page, forward: Bool) {
        self.forward = forward
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { page = p }
        UserDefaults.standard.set(p.rawValue, forKey: Self.pageKey)
        Log.write("onboarding page \(p.rawValue)")
    }

    /// Neither permission sends a notification when granted: look once a second while the window is up.
    private func watchPermissions() {
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let screen = Capture.hasPermission, ax = PageInfo.isTrusted
                if screen != self.screenAccess { withAnimation(.spring) { self.screenAccess = screen } }
                if ax != self.accessibility { withAnimation(.spring) { self.accessibility = ax } }
            }
        }
    }

    private lazy var closer = WindowCloser { [weak self] in
        guard let self, !Prefs.onboarded else { return }
        self.finish(tutorial: false)
    }
}

/// Calls back when the window's close button is used.
final class WindowCloser: NSObject, NSWindowDelegate {
    private let onClose: @MainActor () -> Void
    init(_ onClose: @escaping @MainActor () -> Void) { self.onClose = onClose }
    func windowWillClose(_ notification: Notification) { MainActor.assumeIsolated { onClose() } }
}

/// The plain centered window onboarding and the tutorial share: no title bar to speak of, the content runs to the
/// top edge, and dragging anywhere moves it.
@MainActor
enum ShowcaseWindow {
    static func make<V: View>(size: NSSize, view: V) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view)
        w.center()
        return w
    }

    /// Just this window, drawn even when other windows cover it.
    static func snapshot(_ window: NSWindow?, to name: String, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let window else { return }
            let id = CGWindowID(window.windowNumber), size = window.frame.size
            let url = Paths.dataDir.appendingPathComponent(name)
            Task {
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                    guard let w = content.windows.first(where: { $0.windowID == id }) else { throw Capture.Failure.noDisplay }
                    let config = SCStreamConfiguration()
                    config.width = Int(size.width * 2)
                    config.height = Int(size.height * 2)
                    config.showsCursor = false
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
                    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                    else { throw Capture.Failure.encode }
                    try png.write(to: url)
                    Log.write("\(name) saved")
                } catch {
                    Log.write("\(name) failed: \(error.localizedDescription)")
                }
            }
        }
    }
}

// MARK: The pages

struct OnboardingView: View {
    @ObservedObject var model: Onboarding

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page(model.page)
                    .id(model.page)
                    .transition(.asymmetric(
                        insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .move(edge: model.forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            footer
        }
        .frame(width: 640, height: 500)
        .background(Backdrop())
    }

    @ViewBuilder
    private func page(_ p: Onboarding.Page) -> some View {
        switch p {
        case .welcome: WelcomePage()
        case .trail: TrailPage()
        case .how: HowPage()
        case .learns: LearnsPage()
        case .permissions: PermissionsPage(model: model)
        case .shortcut: ShortcutPage()
        case .ready: ReadyPage()
        }
    }

    private var footer: some View {
        HStack {
            if model.page != .welcome {
                Button("Back") { model.back() }.buttonStyle(.plain).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Onboarding.Page.allCases, id: \.self) { p in
                    Capsule()
                        .fill(p == model.page ? Tint.blue : Color.primary.opacity(0.15))
                        .frame(width: p == model.page ? 18 : 7, height: 7)
                }
            }
            .animation(.spring(response: 0.35), value: model.page)
            Spacer()
            switch model.page {
            case .welcome:
                BigButton(title: "Show me") { model.next() }
            case .permissions:
                BigButton(title: model.screenAccess ? "Continue" : "Continue without it", filled: model.screenAccess) { model.next() }
            case .ready:
                HStack(spacing: 10) {
                    BigButton(title: "Skip", filled: false) { model.finish(tutorial: false) }
                    BigButton(title: "Take the tutorial") { model.finish(tutorial: true) }
                }
            default:
                BigButton(title: "Continue") { model.next() }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
    }
}

/// A soft wash of the app's colors behind every page.
private struct Backdrop: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [Tint.blue.opacity(0.16), .clear], center: .topLeading, startRadius: 10, endRadius: 520)
            RadialGradient(colors: [Tint.purple.opacity(0.12), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 480)
        }
        .ignoresSafeArea()
    }
}

/// One app on the trail: its tile, and what you were doing there.
private struct Stop: Identifiable {
    let id: Int
    let app: String
    let icon: String
    let color: Color
    let time: String
    let doing: String

    static let trail: [Stop] = [
        Stop(id: 0, app: "Figma", icon: "pencil.and.outline", color: Tint.purple, time: "9:02", doing: "Pricing page"),
        Stop(id: 1, app: "Slack", icon: "number", color: Color(red: 0.29, green: 0.08, blue: 0.29), time: "9:14", doing: "Checkout bug"),
        Stop(id: 2, app: "Mail", icon: "envelope.fill", color: Tint.blue, time: "9:21", doing: "Q3 budget"),
        Stop(id: 3, app: "YouTube", icon: "play.rectangle.fill", color: Tint.red, time: "9:30", doing: "Just one video"),
    ]
}

private struct AppTile: View {
    let stop: Stop
    var size: CGFloat = 54

    var body: some View {
        Image(systemName: stop.icon).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(stop.color.gradient))
    }
}

/// Attention hopping from app to app, a dot left at each stop, then the way back to the first.
private struct WelcomePage: View {
    /// 0...3: at that stop. 4: back at the first.
    @State private var at = 0
    @State private var shown = false
    @State private var loop: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 30) {
            VStack(spacing: 14) {
                HStack(spacing: 30) {
                    ForEach(Stop.trail) { stop in
                        let here = at == stop.id || (at == 4 && stop.id == 0)
                        VStack(spacing: 10) {
                            AppTile(stop: stop)
                                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(at == 4 && stop.id == 0 ? Tint.green : Tint.blue, lineWidth: here ? 3 : 0)
                                    .padding(-5))
                                .scaleEffect(here ? 1.15 : 0.92)
                                .opacity(here || at == 4 || stop.id <= at ? 1 : 0.45)
                            Circle().fill(Tint.blue).frame(width: 7, height: 7)
                                .opacity(stop.id < at || at == 4 ? 1 : 0)
                        }
                    }
                }
                Group {
                    if at == 4 {
                        Label("Back to Pricing page", systemImage: "arrow.uturn.backward.circle.fill")
                            .foregroundStyle(Tint.green)
                    } else {
                        Text(Stop.trail[at].doing).foregroundStyle(.secondary)
                    }
                }
                .font(.callout.weight(.semibold))
                .frame(height: 20)
                .id(at)
                .transition(.opacity)
            }
            .frame(height: 170)
            VStack(spacing: 10) {
                Text(Help.entry("onboarding.promise")?.title ?? "")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                CatalogText(id: "onboarding.promise").font(.title3).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 470)
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
        }
        .padding(.top, 40)
        .onAppear {
            withAnimation(.easeOut(duration: 0.6).delay(0.2)) { shown = true }
            loop = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(at == 4 ? 2.4 : 1.1))
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { at = (at + 1) % 5 }
                }
            }
        }
        .onDisappear { loop?.cancel() }
    }
}

// MARK: The stack: what you're on, what you jumped from, what got done

/// A task in the onboarding animations.
private struct Chip: Identifiable, Equatable {
    let id: String
    let name: String
    let icon: String
    let color: Color

    static let pricing = Chip(id: "pricing", name: "Pricing page", icon: "pencil.and.outline", color: Tint.purple)
    static let bug = Chip(id: "bug", name: "Checkout bug", icon: "number", color: Color(red: 0.29, green: 0.08, blue: 0.29))
    static let budget = Chip(id: "budget", name: "Q3 budget", icon: "envelope.fill", color: Tint.blue)
}

/// One moment of the stack: what's current, Up next top first, what's done, and the line in the log beside it.
private struct Beat {
    let current: Chip?
    let upNext: [Chip]
    let done: [Chip]
    let time: String
    let event: String
    let finished: Bool

    /// Push, push, then pop all the way back: the morning gets away, and everything started still gets done.
    static let morning: [Beat] = [
        Beat(current: .pricing, upNext: [], done: [], time: "9:02", event: "Start the pricing page", finished: false),
        Beat(current: .bug, upNext: [.pricing], done: [], time: "9:14", event: "Slack: checkout is broken", finished: false),
        Beat(current: .budget, upNext: [.bug, .pricing], done: [], time: "9:31", event: "Finance needs the Q3 budget", finished: false),
        Beat(current: .bug, upNext: [.pricing], done: [.budget], time: "9:48", event: "Budget sent", finished: true),
        Beat(current: .pricing, upNext: [], done: [.budget, .bug], time: "10:40", event: "Checkout fixed", finished: true),
        Beat(current: nil, upNext: [], done: [.budget, .bug, .pricing], time: "11:15", event: "Pricing page shipped", finished: true),
    ]
}

/// The panel as a stack: a new task drops into Currently and pushes the last one down to Up next; finishing one
/// checks it off and the top of Up next rises back up. Beside it, the morning that made it happen.
private struct TrailPage: View {
    @State private var step = 0
    /// The current task is being checked off, just before it pops.
    @State private var checking = false
    @State private var loop: Task<Void, Never>?
    @Namespace private var names

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Help.entry("onboarding.trail")?.title ?? "").font(.system(size: 24, weight: .bold, design: .rounded))
                CatalogText(id: "onboarding.trail").font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(0...step, id: \.self) { i in
                        let b = Beat.morning[i]
                        HStack(spacing: 10) {
                            Text(b.time).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 36, alignment: .leading)
                            Image(systemName: b.finished ? "checkmark.circle.fill" : "arrow.turn.down.right")
                                .foregroundStyle(b.finished ? Tint.green : Tint.orange)
                            Text(b.event).font(.callout).foregroundStyle(i == step ? .primary : .secondary)
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    if step == Beat.morning.count - 1 {
                        Label("Everything you started, finished", systemImage: "sparkles")
                            .font(.callout.weight(.semibold)).foregroundStyle(Tint.green)
                            .padding(.top, 4)
                            .transition(.opacity)
                    }
                }
                .frame(width: 250, alignment: .topLeading)
                StackPanel(beat: Beat.morning[step], checking: checking, names: names)
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            loop = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(step == Beat.morning.count - 1 ? 3.4 : 1.9))
                    let following = (step + 1) % Beat.morning.count
                    // Finishing: tick the circle first, then let it go and bring the next one up.
                    if following > 0, Beat.morning[following].finished {
                        withAnimation(.spring(response: 0.3)) { checking = true }
                        try? await Task.sleep(for: .milliseconds(650))
                    }
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.78)) {
                        checking = false
                        step = following
                    }
                }
            }
        }
        .onDisappear { loop?.cancel() }
    }
}

/// A small copy of the real panel, every task a chip that moves between Currently, Up next and Done.
private struct StackPanel: View {
    let beat: Beat
    let checking: Bool
    let names: Namespace.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Currently").font(.callout.weight(.bold))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [4]))
                    .frame(height: 40)
                if let c = beat.current {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().strokeBorder(checking ? Tint.green : .secondary, lineWidth: 1.4)
                            if checking {
                                Circle().fill(Tint.green)
                                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 15, height: 15)
                        ChipView(chip: c, big: true).matchedGeometryEffect(id: c.id, in: names)
                    }
                    .padding(.horizontal, 6)
                } else {
                    Text("All clear").font(.callout).foregroundStyle(.secondary).padding(.horizontal, 10)
                }
            }
            Text("Up next").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(beat.upNext.enumerated()), id: \.element.id) { i, c in
                    HStack(spacing: 6) {
                        Text("\(i + 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary).frame(width: 10)
                        ChipView(chip: c).matchedGeometryEffect(id: c.id, in: names)
                    }
                }
                if beat.upNext.isEmpty {
                    Text("Nothing waiting").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .frame(minHeight: 58, alignment: .top)
            Divider()
            HStack(spacing: 6) {
                Text("Done").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(beat.done) { c in
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Tint.green)
                        .matchedGeometryEffect(id: c.id, in: names)
                        .help(c.name)
                }
            }
            .frame(height: 18)
        }
        .padding(14)
        .frame(width: 270, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
    }
}

private struct ChipView: View {
    let chip: Chip
    var big = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: chip.icon).font(.system(size: big ? 10 : 8, weight: .bold)).foregroundStyle(.white)
                .frame(width: big ? 20 : 16, height: big ? 20 : 16)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(chip.color.gradient))
            Text(chip.name).font((big ? Font.callout : .caption).weight(.semibold))
        }
        .padding(.horizontal, 8).padding(.vertical, big ? 5 : 4)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
    }
}

// MARK: Three things to know

/// Three beats, lit one after another on a loop, each acted out with a piece of the panel.
private struct HowPage: View {
    @State private var beat = 0
    @State private var loop: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 24) {
            Text("Three things to know").font(.system(size: 26, weight: .bold, design: .rounded))
            HStack(alignment: .top, spacing: 16) {
                BeatCard(number: 1, id: "onboarding.work", lit: beat == 0) { StartScene(active: beat == 0) }
                BeatCard(number: 2, id: "onboarding.jump", lit: beat == 1) { SidetrackedScene(active: beat == 1) }
                BeatCard(number: 3, id: "onboarding.back", lit: beat == 2) { FinishScene(active: beat == 2) }
            }
            .padding(.horizontal, 28)
        }
        .padding(.top, 32)
        .onAppear {
            loop = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(4.2))
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { beat = (beat + 1) % 3 }
                }
            }
        }
        .onDisappear { loop?.cancel() }
    }
}

private struct BeatCard<Scene: View>: View {
    let number: Int
    let id: String
    let lit: Bool
    @ViewBuilder var scene: () -> Scene

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            scene()
                .frame(height: 104)
                .frame(maxWidth: .infinity)
                .background(Pane(shape: RoundedRectangle(cornerRadius: 12, style: .continuous)))
            HStack(spacing: 6) {
                Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 18, height: 18).background(Circle().fill(lit ? Tint.blue : Color.gray.opacity(0.5)))
                Text(Help.entry(id)?.title ?? "").font(.headline)
            }
            CatalogText(id: id).font(.callout).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
        .scaleEffect(lit ? 1.03 : 0.97)
        .opacity(lit ? 1 : 0.6)
    }
}

/// The bar, started three ways in turn: typed, said, or picked up by the AI.
private struct StartScene: View {
    let active: Bool
    /// 0 type, 1 say, 2 AI.
    @State private var mode = 0
    @State private var typed = ""

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: mode == 2 ? "sparkles" : "plus.circle.fill").foregroundStyle(Tint.blue)
                Group {
                    switch mode {
                    case 0:
                        HStack(spacing: 1) {
                            Text(typed.isEmpty ? "What are you working on?" : typed).foregroundStyle(typed.isEmpty ? .secondary : .primary)
                            Rectangle().fill(Tint.blue).frame(width: 1.5, height: 12)
                        }
                    case 1:
                        HStack(spacing: 2) {
                            ForEach(0..<14, id: \.self) { i in
                                Capsule().fill(Tint.red.opacity(0.8))
                                    .frame(width: 3, height: CGFloat([5, 11, 7, 14, 6, 10, 15, 8, 12, 5, 9, 13, 6, 8][i]))
                            }
                        }
                    default:
                        (Text("Pricing page").fontWeight(.semibold) + Text("?"))
                    }
                }
                .font(.caption)
                .transition(.opacity)
                Spacer(minLength: 0)
                Image(systemName: mode == 2 ? "checkmark" : "arrow.up").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 18, height: 18).background(Circle().fill(Tint.blue))
            }
            .padding(.leading, 9).padding(.trailing, 5).padding(.vertical, 6)
            .background(Capsule().fill(.regularMaterial))
            HStack(spacing: 10) {
                ForEach(Array(["keyboard", "mic.fill", "sparkles"].enumerated()), id: \.offset) { i, icon in
                    Label(["Type", "Say", "AI"][i], systemImage: icon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(mode == i ? Tint.blue : .secondary)
                }
            }
        }
        .padding(.horizontal, 8)
        .task(id: active) {
            mode = 0
            typed = ""
            guard active else { return }
            for ch in "Pricing page" {
                guard !Task.isCancelled else { return }
                typed.append(ch)
                try? await Task.sleep(for: .milliseconds(55))
            }
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation { mode = 1 }
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation { mode = 2 }
        }
    }
}

/// A new task drops in on top; what you were on slides down to Up next.
private struct SidetrackedScene: View {
    let active: Bool
    @State private var pushed = false
    @Namespace private var names

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Currently").font(.system(size: 10, weight: .bold))
            Group {
                if pushed { ChipView(chip: .bug).matchedGeometryEffect(id: Chip.bug.id, in: names).transition(.move(edge: .top).combined(with: .opacity)) }
                else { ChipView(chip: .pricing).matchedGeometryEffect(id: Chip.pricing.id, in: names) }
            }
            .frame(height: 24, alignment: .leading)
            Text("Up next").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            Group {
                if pushed {
                    HStack(spacing: 4) {
                        Text("1").font(.system(size: 9, weight: .bold)).foregroundStyle(Tint.orange)
                        ChipView(chip: .pricing).matchedGeometryEffect(id: Chip.pricing.id, in: names)
                    }
                }
            }
            .frame(height: 24, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .task(id: active) {
            pushed = false
            guard active else { return }
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) { pushed = true }
        }
    }
}

/// "Back to" runs down, you're on it, and it gets checked off.
private struct FinishScene: View {
    let active: Bool
    @State private var phase = 0
    @State private var run = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if phase == 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Back to Pricing page").font(.caption.weight(.bold))
                    GeometryReader { g in
                        Capsule().fill(Color.primary.opacity(0.08))
                            .overlay(alignment: .leading) { Capsule().fill(Tint.green.gradient).frame(width: run ? 0 : g.size.width) }
                    }
                    .frame(height: 5)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.regularMaterial))
                .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    ZStack {
                        Circle().strokeBorder(phase == 2 ? Tint.green : .secondary, lineWidth: 1.4)
                        if phase == 2 {
                            Circle().fill(Tint.green)
                            Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 15, height: 15)
                    ChipView(chip: .pricing)
                }
                .transition(.scale.combined(with: .opacity))
                if phase == 2 {
                    Text("Finished").font(.caption.weight(.semibold)).foregroundStyle(Tint.green).transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 10)
        .task(id: active) {
            phase = 0
            run = false
            guard active else { return }
            withAnimation(.linear(duration: 1.8)) { run = true }
            try? await Task.sleep(for: .seconds(1.9))
            withAnimation(.spring) { phase = 1 }
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.spring) { phase = 2 }
        }
    }
}

// MARK: It learns what goes with what

/// A window or tab you switched to, and the task it turns out to belong to.
private struct Seen: Identifiable {
    let id: Int
    let app: String
    let title: String
    let icon: String
    let task: Chip

    static let all: [Seen] = [
        Seen(id: 0, app: "Figma", title: "Pricing v3", icon: "pencil.and.outline", task: .pricing),
        Seen(id: 1, app: "Slack", title: "#checkout-alerts", icon: "number", task: .bug),
        Seen(id: 2, app: "Chrome", title: "Stripe docs: pricing tables", icon: "globe", task: .pricing),
        Seen(id: 3, app: "Terminal", title: "checkout-service", icon: "terminal.fill", task: .bug),
        Seen(id: 4, app: "Chrome", title: "Sentry: CardDeclined", icon: "globe", task: .bug),
    ]
}

/// Windows you pass through slide into the task they belong to, one by one.
private struct LearnsPage: View {
    @State private var sorted = 0
    @State private var loop: Task<Void, Never>?
    @Namespace private var names

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Help.entry("onboarding.learns")?.title ?? "").font(.system(size: 24, weight: .bold, design: .rounded))
                CatalogText(id: "onboarding.learns").font(.callout).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("You switch to").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Seen.all.filter { $0.id >= sorted }) { s in
                        window(s).matchedGeometryEffect(id: s.id, in: names)
                    }
                }
                .frame(width: 240, alignment: .topLeading)
                VStack(spacing: 12) {
                    bucket(.pricing)
                    bucket(.bug)
                }
            }
        }
        .padding(.horizontal, 36)
        .padding(.top, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            loop = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(sorted == Seen.all.count ? 2.8 : 1.1))
                    withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                        sorted = sorted == Seen.all.count ? 0 : sorted + 1
                    }
                }
            }
        }
        .onDisappear { loop?.cancel() }
    }

    private func window(_ s: Seen, small: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: s.icon).font(.system(size: small ? 9 : 11, weight: .semibold)).foregroundStyle(.secondary)
            Text("\(s.app) · \(s.title)").font(small ? .caption2 : .caption).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, small ? 3 : 6)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(small ? 0.06 : 0.08)))
    }

    private func bucket(_ task: Chip) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ChipView(chip: task, big: true)
            ForEach(Seen.all.filter { $0.id < sorted && $0.task == task }) { s in
                window(s, small: true).matchedGeometryEffect(id: s.id, in: names)
            }
        }
        .padding(10)
        .frame(width: 250, alignment: .topLeading)
        .frame(minHeight: 96, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .shadow(color: .black.opacity(0.1), radius: 8, y: 3)
    }
}

private struct PermissionsPage: View {
    @ObservedObject var model: Onboarding

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Two switches in System Settings").font(.system(size: 26, weight: .bold, design: .rounded))
                Text("Sidetrack only looks at which window is in front. Here's what each switch is for.")
                    .foregroundStyle(.secondary)
            }
            PermissionRow(icon: "rectangle.dashed.badge.record", tint: Tint.blue, id: "onboarding.screen",
                          state: model.screenAccess ? .on : .ask) { model.allowScreen() }
            PermissionRow(icon: "hand.raised.fill", tint: Tint.indigo, id: "onboarding.accessibility",
                          state: model.accessibility ? .on : .ask) { model.allowAccessibility() }
            PermissionRow(icon: "mic.fill", tint: Tint.red, id: "onboarding.microphone", state: .later) {}
            if !model.screenAccess {
                Text("If macOS asks to quit and reopen Sidetrack, go ahead. This window comes back where you left it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 40)
        .padding(.top, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PermissionRow: View {
    enum State { case ask, on, later }
    let icon: String
    let tint: Color
    let id: String
    let state: State
    let allow: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 3) {
                Text(Help.entry(id)?.title ?? "").font(.headline)
                CatalogText(id: id).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            switch state {
            case .on:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(Tint.green)
                    .symbolEffect(.bounce, value: state == .on)
                    .transition(.scale.combined(with: .opacity))
            case .ask:
                BigButton(title: "Allow", small: true, action: allow)
            case .later:
                Text("Later").font(.callout).foregroundStyle(.secondary)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(14)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
    }
}

private struct ShortcutPage: View {
    @State private var pressed = false
    @State private var talking = false
    @State private var loop: Task<Void, Never>?

    private var keys: [String] {
        guard let label = Prefs.shortcut?.label else { return [] }
        // "⌥⇧Space": one cap per modifier symbol, then the key.
        var caps: [String] = []
        var rest = Substring(label)
        while let c = rest.first, "⌃⌥⇧⌘".contains(c) { caps.append(String(c)); rest = rest.dropFirst() }
        if !rest.isEmpty { caps.append(String(rest)) }
        return caps
    }

    var body: some View {
        VStack(spacing: 26) {
            Text("One shortcut, from any app").font(.system(size: 26, weight: .bold, design: .rounded))
            if keys.isEmpty {
                Text("No shortcut is set. Click the menu bar icon instead, or set one in Settings.").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 10) {
                    ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                        Text(key)
                            .font(.system(size: key.count > 1 ? 20 : 28, weight: .medium, design: .rounded))
                            .frame(minWidth: 64, minHeight: 64)
                            .padding(.horizontal, key.count > 1 ? 18 : 0)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.15)))
                            .shadow(color: .black.opacity(pressed ? 0.02 : 0.12), radius: pressed ? 1 : 4, y: pressed ? 1 : 4)
                            .offset(y: pressed ? 3 : 0)
                    }
                }
                HStack(spacing: 18) {
                    ModeCard(title: "Tap", subtitle: "to type", lit: !talking) {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill").foregroundStyle(Tint.blue)
                            Text(talking ? "Sidetracked?" : "Fix the checkout bug").font(.callout)
                            Rectangle().fill(Tint.blue).frame(width: 2, height: 16).opacity(talking ? 0 : 1)
                        }
                    }
                    ModeCard(title: "Hold", subtitle: "to talk, let go to send", lit: talking) {
                        HStack(spacing: 3) {
                            ForEach(0..<12, id: \.self) { i in
                                Capsule().fill(Tint.red.opacity(0.8))
                                    .frame(width: 4, height: talking ? CGFloat([8, 18, 12, 22, 9, 16, 24, 11, 19, 7, 14, 10][i]) : 4)
                            }
                        }
                        .frame(height: 26)
                    }
                }
            }
            CatalogText(id: "onboarding.shortcut").font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 440)
        }
        .padding(.top, 36)
        .onAppear {
            // A tap, a pause, a long hold, over and over.
            loop = Task {
                while !Task.isCancelled {
                    withAnimation(.spring(response: 0.15)) { pressed = true; talking = false }
                    try? await Task.sleep(for: .milliseconds(180))
                    withAnimation(.spring(response: 0.2)) { pressed = false }
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.spring(response: 0.15)) { pressed = true }
                    withAnimation(.easeInOut(duration: 0.3).repeatCount(5)) { talking = true }
                    try? await Task.sleep(for: .seconds(1.8))
                    withAnimation(.spring(response: 0.2)) { pressed = false; talking = false }
                    try? await Task.sleep(for: .seconds(1.2))
                }
            }
        }
        .onDisappear { loop?.cancel() }
    }
}

private struct ModeCard<Demo: View>: View {
    let title: String
    let subtitle: String
    let lit: Bool
    @ViewBuilder var demo: () -> Demo

    var body: some View {
        VStack(spacing: 10) {
            demo().frame(height: 30)
            HStack(spacing: 4) {
                Text(title).font(.headline)
                Text(subtitle).foregroundStyle(.secondary)
            }
            .font(.callout)
        }
        .frame(width: 210)
        .padding(.vertical, 14)
        .background(Pane(shape: RoundedRectangle(cornerRadius: 16, style: .continuous), tint: nil))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(lit ? Tint.blue.opacity(0.6) : .clear, lineWidth: 1.5))
        .scaleEffect(lit ? 1.03 : 1)
    }
}

private struct ReadyPage: View {
    @State private var drawn = false

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle().fill(Tint.green.opacity(0.15)).frame(width: 110, height: 110)
                    .scaleEffect(drawn ? 1 : 0.6)
                Check()
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(Tint.green, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                    .frame(width: 48, height: 40)
            }
            .frame(height: 170)
            Text("You're set").font(.system(size: 30, weight: .bold, design: .rounded))
            HStack(spacing: 8) {
                Text("Look for").foregroundStyle(.secondary)
                Image(systemName: "scope").font(.headline)
                    .padding(6).background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                Text("in your menu bar.").foregroundStyle(.secondary)
            }
            CatalogText(id: "onboarding.ready").foregroundStyle(.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 420)
            Text("The tutorial walks you through the real panel on sample tasks. Two minutes.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 30)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.15)) { drawn = true } }
    }
}

private struct Check: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

// MARK: Shared pieces

/// A catalog entry's body as plain text.
struct CatalogText: View {
    let id: String
    var body: some View { Text(Help.entry(id)?.body ?? "").fixedSize(horizontal: false, vertical: true) }
}

/// A rounded button: filled blue for the way forward, a soft pane otherwise.
struct BigButton: View {
    let title: String
    var filled = true
    var small = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font((small ? Font.callout : .body).weight(.semibold))
                .foregroundStyle(filled ? Color.white : Color.primary)
                .padding(.horizontal, small ? 14 : 20)
                .padding(.vertical, small ? 6 : 9)
                .background {
                    if filled { Capsule().fill(Tint.blue.gradient) } else { Pane(shape: Capsule()) }
                }
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
    }
}
