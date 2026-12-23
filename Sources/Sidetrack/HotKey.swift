import AppKit
import Carbon.HIToolbox

/// A key combination for the system-wide shortcut, in Carbon terms, with how to show it.
struct Shortcut: Equatable {
    var keyCode: Int
    var modifiers: Int
    var label: String

    /// ⌥⇧Space. One hand can hold it while you talk. ⌃⌥Space clashed with shortcuts people already had, and
    /// ⌃⌥⌘S was too many keys to hold.
    static let standard = Shortcut(keyCode: kVK_Space, modifiers: optionKey | shiftKey, label: "⌥⇧Space")

    /// The combination pressed, or nil when it has no ⌃, ⌥ or ⌘ (a bare key would fire while typing).
    init?(_ e: NSEvent) {
        let flags = e.modifierFlags
        let code = Int(e.keyCode)
        let fKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
        guard !flags.intersection([.control, .option, .command]).isEmpty || fKeys.contains(code) else { return nil }
        var mods = 0, label = ""
        if flags.contains(.control) { mods |= controlKey; label += "⌃" }
        if flags.contains(.option) { mods |= optionKey; label += "⌥" }
        if flags.contains(.shift) { mods |= shiftKey; label += "⇧" }
        if flags.contains(.command) { mods |= cmdKey; label += "⌘" }
        let names = [kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫",
                     kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        if let i = fKeys.firstIndex(of: code) {
            label += "F\(i + 1)"
        } else {
            label += names[code] ?? (e.charactersIgnoringModifiers ?? "?").uppercased()
        }
        self.init(keyCode: code, modifiers: mods, label: label)
    }

    init(keyCode: Int, modifiers: Int, label: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.label = label
    }
}

/// The system-wide shortcut. Carbon hotkeys need no Accessibility permission. It reports both halves of the
/// press, because one key does two jobs: a tap types, a hold talks and letting go sends.
@MainActor
final class HotKey {
    static let shared = HotKey()
    var onDown: (() -> Void)?
    var onUp: (() -> Void)?
    /// Esc, while it is grabbed (`grabEscape`).
    var onEscape: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var escapeRef: EventHotKeyRef?
    private var installed = false
    private var down = false
    private var watchdog: Task<Void, Never>?

    private static let shortcutID: UInt32 = 1
    private static let escapeID: UInt32 = 2

    private func install() {
        guard !installed else { return }
        installed = true
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            let pressed = event.map { GetEventKind($0) == UInt32(kEventHotKeyPressed) } ?? true
            var key = EventHotKeyID()
            if let event {
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            }
            let escape = key.id == HotKey.escapeID
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if escape {
                        if pressed { HotKey.shared.onEscape?() }
                    } else {
                        HotKey.shared.fire(pressed: pressed)
                    }
                }
            }
            return noErr
        }, specs.count, &specs, nil, nil)
    }

    /// Takes Esc from every app for a few seconds, so a check-in that popped up without the keyboard can still
    /// be stopped. Always paired with `releaseEscape`: Esc must never stay taken.
    func grabEscape() {
        install()
        guard escapeRef == nil else { return }
        let id = EventHotKeyID(signature: OSType(0x5344_5452), id: Self.escapeID)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &escapeRef)
    }

    func releaseEscape() {
        if let escapeRef { UnregisterEventHotKey(escapeRef) }
        escapeRef = nil
    }

    /// Registers the shortcut saved in Settings, replacing the one before.
    func apply() {
        suspend()
        install()
        guard let s = Prefs.shortcut else { return Log.write("hotkey off") }
        let id = EventHotKeyID(signature: OSType(0x5344_5452), id: Self.shortcutID)  // "SDTR"
        let status = RegisterEventHotKey(UInt32(s.keyCode), UInt32(s.modifiers), id, GetApplicationEventTarget(), 0, &ref)
        Log.write(status == noErr ? "hotkey \(s.label) registered" : "hotkey \(s.label) register failed: \(status)")
    }

    /// Lets go of the shortcut, so Settings can record a new one without firing it.
    func suspend() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        if down { fire(pressed: false) }
    }

    private func fire(pressed: Bool) {
        guard pressed != down else { return }   // key repeat, or a release we already acted on
        down = pressed
        watchdog?.cancel()
        if pressed {
            watchdogStart()
            onDown?()
        } else {
            onUp?()
        }
    }

    /// macOS sends the release when the key comes up. The key state it reports while a shortcut key is held cannot be
    /// trusted (it reads "up" while held), so a release is never guessed; only a stuck key is cut off, so the mic is
    /// never left open.
    private func watchdogStart() {
        watchdog = Task { [weak self] in
            try? await Task.sleep(for: .seconds(45))
            guard !Task.isCancelled, let self, self.down else { return }
            Log.write("hotkey held 45s, ended")
            self.fire(pressed: false)
        }
    }
}
