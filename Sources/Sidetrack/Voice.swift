import CoreAudio
import Foundation

/// Turns what you said to a check-in into one of its answers. Clear phrasings are read here, at once;
/// anything else goes to the AI (`AIClient.interpret`), and failing that it stays in the field for you.
/// What can be said, and what each answer does, lives in `VoiceCommand`.
enum VoiceIntent {
    /// Answer and the line shown while it waits to lock in, or nil when this can't tell.
    static func parse(_ heard: String, _ c: CheckIn) -> (CheckInAction, String)? {
        let w = Words(heard)
        guard !w.norm.isEmpty else { return nil }
        func say(_ command: VoiceCommand, _ args: VoiceArgs = VoiceArgs()) -> (CheckInAction, String)? {
            command.available(c) ? command.make(c, args) : nil
        }
        let app = Words(c.place.scopeName).norm.joined(separator: " ")
        let finished = w.has(VoiceCommand.done.phrases)

        // About the app first: "don't ask while I'm on this" is not a new task, "this whole app" not a glance.
        if w.has(VoiceCommand.ignoreForNow.phrases), let a = say(.ignoreForNow) { return a }
        if w.has(VoiceCommand.ignoreApp.phrases + ["ignore \(app)"]) { return say(.ignoreApp) }
        if w.has(VoiceCommand.sameApp.phrases), let a = say(.sameApp) { return a }

        // About Sidetrack itself, before anything can read "wake up" as a task's name.
        if w.has(VoiceCommand.wake.phrases) { return say(.wake) }

        // "I moved on to X", "I'm quickly doing X", "switching to X". Done first? Then finish and start it.
        if let (at, phrase) = w.first(of: VoiceCommand.new.phrases) {
            let name = w.rest(after: at)
            if name.isEmpty || pronouns.contains(Words(name).norm.joined(separator: " ")) {
                // "Still working on it" is the same task; "quickly doing this" is something new the AI may have named.
                if phrase.contains("working on") || phrase == "doing", w.has("still"), let a = say(.same) { return a }
                if !c.suggestion.trimmed.isEmpty { return say(.new, VoiceArgs(name: c.suggestion, finished: finished)) }
            } else {
                if let t = match(name, in: c.jumpedFrom) { return say(.resume, VoiceArgs(task: t, finished: finished)) }
                if let current = c.current, score(name, current.name) >= 0.6 { return say(.same) }
                return say(.new, VoiceArgs(name: name, finished: finished))
            }
        }

        // After "moved on to X", so "switching to the sleep study" stays a task.
        if w.has(VoiceCommand.sleep.phrases), let a = say(.sleep, VoiceArgs(minutes: sleepMinutes(w))) { return a }

        if let (at, _) = w.first(of: VoiceCommand.resume.phrases) {
            let name = w.rest(after: at)
            // You said "back", so a looser match is enough.
            if let t = match(name, in: c.jumpedFrom, atLeast: 0.5) ?? c.resume {
                return say(.resume, VoiceArgs(task: t, finished: finished))
            }
            if name.isEmpty || pronouns.contains(Words(name).norm.joined(separator: " ")) { return say(.same) }
            return nil
        }

        if finished, let a = say(.done) { return a }
        // Distracted looks back at time already gone.
        if w.has(VoiceCommand.distracted.phrases) { return say(.distracted, VoiceArgs(minutes: minutesSaid(w))) }
        if w.has(VoiceCommand.glance.phrases) { return say(.glance) }
        if w.has(VoiceCommand.same.phrases), let a = say(.same) { return a }
        // Just a task's name.
        if let t = match(heard, in: c.jumpedFrom) { return say(.resume, VoiceArgs(task: t)) }
        if let current = c.current, score(heard, current.name) >= 0.6 { return say(.same) }
        return nil
    }

    /// The AI's reading turned into an answer. Nil for a command this check-in doesn't offer.
    static func answer(_ read: VoiceRead, heard: String, _ c: CheckIn) -> (CheckInAction, String)? {
        guard let command = VoiceCommand.named(read.action), command.available(c) else { return nil }
        let task = read.task_id.flatMap(UUID.init(uuidString:)).flatMap { id in
            (c.jumpedFrom + [c.resume].compactMap { $0 }).first { $0.id == id }
        }
        return command.make(c, VoiceArgs(task: task, name: read.task_name ?? heard,
                                         finished: read.finished ?? false, minutes: read.minutes))
    }

    /// How long to sleep: "for an hour", "for 45 minutes", or 1440 for "the rest of the day".
    private static func sleepMinutes(_ w: Words) -> Double? {
        if w.has("today", "the day", "rest of the day", "tonight", "for good") { return 1440 }
        return minutesSaid(w)
    }

    /// "for the last 20 minutes", "half an hour", "an hour": how long, in minutes.
    private static func minutesSaid(_ w: Words) -> Double? {
        if w.has("half an hour", "half hour") { return 30 }
        let numbers: [String: Double] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "five": 5, "ten": 10,
                                         "fifteen": 15, "twenty": 20, "thirty": 30, "forty": 40, "forty five": 45]
        for (i, word) in w.norm.enumerated() where i > 0 {
            let unit: Double
            switch word {
            case "minute", "minutes", "min", "mins": unit = 1
            case "hour", "hours": unit = 60
            default: continue
            }
            let before = w.norm[i - 1]
            if let n = Double(before) ?? numbers[before] { return n * unit }
        }
        return nil
    }

    private static let pronouns: Set<String> = [
        "it", "this", "that", "the same thing", "same thing", "this thing", "that thing", "something",
        "something else", "am doing this", "doing this", "this now", "it now", "work",
    ]

    /// The jumped-from task whose name best matches what was said, if any matches well enough.
    private static func match(_ said: String, in tasks: [FocusTask], atLeast: Double = 0.75) -> FocusTask? {
        let best = tasks.map { ($0, score(said, $0.name)) }.max { $0.1 < $1.1 }
        guard let best, best.1 >= atLeast else { return nil }
        return best.0
    }

    /// How well the words line up: the larger of the share of the name that was said and the share of what
    /// was said that is in the name, so "the deck" finds "Acme pitch deck". Prefixes count ("deck", "decks").
    private static func score(_ said: String, _ name: String) -> Double {
        let stop: Set<String> = ["the", "a", "an", "to", "for", "of", "and", "on", "with", "my", "in"]
        let s = Words(said).norm.filter { !stop.contains($0) }
        let n = Words(name).norm.filter { !stop.contains($0) }
        guard !s.isEmpty, !n.isEmpty else { return 0 }
        func same(_ a: String, _ b: String) -> Bool {
            a == b || (min(a.count, b.count) >= 4 && (a.hasPrefix(b.prefix(4)) || b.hasPrefix(a.prefix(4))))
        }
        let nameHits = n.filter { w in s.contains { same($0, w) } }.count
        let saidHits = s.filter { w in n.contains { same($0, w) } }.count
        return max(Double(nameHits) / Double(n.count), Double(saidHits) / Double(s.count))
    }
}

/// What was said, word by word: as spoken (for task names) and lowercased without punctuation (for matching).
private struct Words {
    let raw: [String]
    let norm: [String]

    init(_ text: String) {
        var raw: [String] = [], norm: [String] = []
        for word in text.split(whereSeparator: \.isWhitespace) {
            let n = word.lowercased().filter { $0.isLetter || $0.isNumber }
            guard !n.isEmpty else { continue }
            raw.append(word.trimmingCharacters(in: .punctuationCharacters))
            norm.append(n)
        }
        self.raw = raw
        self.norm = norm
    }

    /// Index just past the first place `phrase` appears.
    func find(_ phrase: String) -> Int? {
        let p = phrase.split(separator: " ").map(String.init)
        guard !p.isEmpty, p.count <= norm.count else { return nil }
        for i in 0...(norm.count - p.count) where Array(norm[i..<(i + p.count)]) == p { return i + p.count }
        return nil
    }

    func has(_ phrases: String...) -> Bool { has(phrases) }
    func has(_ phrases: [String]) -> Bool { phrases.contains { find($0) != nil } }

    /// The earliest phrase from the list that was said, and where it ends.
    func first(of phrases: [String]) -> (Int, String)? {
        phrases.compactMap { p in find(p).map { ($0, p) } }.min { $0.0 < $1.0 }
    }

    /// The words after `index`, without leading articles or trailing "real quick"-style filler.
    func rest(after index: Int) -> String {
        var words = Array(raw[index...]), lower = Array(norm[index...])
        while let f = lower.first, ["the", "a", "an", "to", "on", "im", "am"].contains(f) {
            words.removeFirst(); lower.removeFirst()
        }
        for tail in [["real", "quick"], ["for", "a", "sec"], ["for", "a", "second"], ["for", "a", "minute"],
                     ["quickly"], ["now"], ["instead"]] where lower.count > tail.count && Array(lower.suffix(tail.count)) == tail {
            words.removeLast(tail.count); lower.removeLast(tail.count)
        }
        return words.joined(separator: " ")
    }
}

/// The AI's reading of a spoken answer.
struct VoiceRead: Decodable {
    var action: String          // a `VoiceCommand` id
    var task_id: String?
    var task_name: String?
    var finished: Bool?
    var minutes: Double?
}

enum Microphone {
    /// Another app (a call, a meeting) is using the default input, so don't start listening on our own.
    static var busyElsewhere: Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
