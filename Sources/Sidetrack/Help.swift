import SwiftUI

/// Every "how does this work?" answer in one place, as plain data. Settings shows each entry under its control,
/// the Help page lists them all, and `HelpTip` puts one behind an ⓘ anywhere. Add a feature, add an entry here.
enum HelpCategory: String, CaseIterable, Identifiable {
    case general, checkIns, distracted, voice, todo, ai, tracking, apps

    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: return "General"
        case .checkIns: return "Check-ins"
        case .distracted: return "Distracted"
        case .voice: return "Voice"
        case .todo: return "To-do list"
        case .ai: return "AI"
        case .tracking: return "Tracking"
        case .apps: return "Ignored apps"
        }
    }
    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .checkIns: return "questionmark.bubble"
        case .distracted: return "tornado"
        case .voice: return "mic"
        case .todo: return "checklist"
        case .ai: return "sparkles"
        case .tracking: return "clock"
        case .apps: return "eye.slash"
        }
    }
}

struct HelpEntry: Identifiable {
    let id: String
    let category: HelpCategory
    let title: String
    let body: String
}

enum Help {
    static func entry(_ id: String) -> HelpEntry? { byID[id] }

    static func entries(in category: HelpCategory) -> [HelpEntry] { entries.filter { $0.category == category } }

    static func search(_ query: String) -> [HelpEntry] {
        let q = query.trimmed.lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { $0.title.lowercased().contains(q) || $0.body.lowercased().contains(q) }
    }

    private static let byID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })

    /// What the free rules do next to what AI adds, one row per job. The tutorial's last step shows it.
    static let tiers: [(job: String, free: String, ai: String)] = [
        ("New tasks", "The bar, the shortcut, your voice", "Notices new work and names it for you"),
        ("Back to", "Windows you already used for a task", "Also look-alike windows, when it's sure"),
        ("Distracted", "The 🌀 and your sites list", "Feeds and videos that aren't on the list"),
        ("Check-ins", "Asks each time you settle somewhere new", "Stays quiet when it's the same task"),
    ]

    static let entries: [HelpEntry] = [
        // General
        .init(id: "general.overview", category: .general, title: "What Sidetrack does",
              body: "Sidetrack keeps track of the one thing you're doing now and the things you jumped away from, so you can get back to them. It lives in the menu bar and asks a quick question when you settle somewhere new."),
        .init(id: "general.panel", category: .general, title: "The panel",
              body: "Clicking the menu bar icon opens the same panel a check-in pops up in: the question, your answers, what you jumped from, today's numbers and a bar under it for starting something new. A panel you opened yourself closes on esc or a click elsewhere. Clicking the icon while a check-in is waiting does what esc does: closes it, carrying on."),
        .init(id: "general.onboarding", category: .general, title: "Onboarding",
              body: "The window that opens the first time: what Sidetrack does, the permissions it needs and why, and your shortcut. Show it again any time."),
        .init(id: "general.tutorial", category: .general, title: "Tutorial",
              body: "A card beside the panel walks you through using it, one click at a time, on sample tasks. Your own tasks are set aside while it runs and come back exactly as they were."),
        .init(id: "onboarding.promise", category: .general, title: "Always finish what you started.",
              body: "Built for brains that jump: ADHD, too many tabs, or just a busy day. Get pulled away as often as you like. Sidetrack keeps the trail and brings you back, until everything you started is done."),
        .init(id: "onboarding.trail", category: .general, title: "You don't lose focus. You lose your place.",
              body: "Every time something pulls you away, what you were doing drops into Up next. Finish the detour and it comes right back up. Nothing falls through."),
        .init(id: "onboarding.work", category: .general, title: "Start something",
              body: "Type it, say it, or let the AI pick it up from your screen. That's what you're on now."),
        .init(id: "onboarding.jump", category: .general, title: "Get sidetracked",
              body: "Start something else before you finish. What you were on moves to Up next, first in line, so you know exactly what to get back to."),
        .init(id: "onboarding.back", category: .general, title: "Come back and finish",
              body: "It knows which pages and windows belong to which task, so going back puts you right where you were. Work down Up next and everything you started gets done."),
        .init(id: "onboarding.learns", category: .general, title: "It learns what goes with what",
              body: "Sidetrack notices when you switch pages, tabs and windows, and learns which belong to which task. Open any of them later and it knows what you're back on."),
        .init(id: "onboarding.screen", category: .general, title: "Screen Recording",
              body: "Needed. macOS hides window titles without it, and titles are how Sidetrack tells your work apart. Nothing leaves this Mac unless you turn on AI."),
        .init(id: "onboarding.accessibility", category: .general, title: "Accessibility",
              body: "Recommended. Tells chats and pages apart in Claude, Slack and Notion, where every window has the same title."),
        .init(id: "onboarding.microphone", category: .general, title: "Microphone",
              body: "Only if you talk to it. macOS asks the first time you hold the shortcut."),
        .init(id: "onboarding.shortcut", category: .general, title: "Your shortcut",
              body: "Tap it to type what you're on. Hold it to say it, and let go to send. Change it in Settings."),
        .init(id: "onboarding.ready", category: .general, title: "Where it lives",
              body: "Sidetrack sits in your menu bar. It stays quiet until you settle somewhere new, then asks one quick question."),
        .init(id: "tutorial.practice", category: .general, title: "Practice run",
              body: "For a couple of minutes the panel shows sample tasks, so there's something to jump between. Your own tasks are set aside and come back exactly as they were when you finish."),
        .init(id: "tutorial.panel", category: .general, title: "This is Sidetrack",
              body: "Currently, in the gray box, is what you're on, with today's time on it. Up next is your queue: everything you jumped away from, each with where you left off. Under the panel sits the bar for starting something new, and today's numbers."),
        .init(id: "tutorial.jump", category: .general, title: "Get sidetracked",
              body: "Slack: checkout is failing for customers in Europe. That's an hour of digging, not a quick reply. Type \"Fix the checkout bug\" in the bar under the panel and press Return. The pricing page moves to Up next, with where you left off."),
        .init(id: "tutorial.back", category: .general, title: "Go back",
              body: "The fix is in review. Now, what were you doing? Click Pricing page draft in Up next and you're back on it. The bug waits on Up next until the review comes back."),
        .init(id: "tutorial.still", category: .general, title: "Still on it",
              body: "Some windows are part of the task, like the doc you check while you write. Click your task's name in the gray box (or press Return) and this window belongs to it: open it again later and Sidetrack knows you're on this task. Right-click the name to count every window of that app (in a browser, every page of that site)."),
        .init(id: "tutorial.ignore", category: .general, title: "Ignore",
              body: "Some apps are never a task: music, a calculator, your password manager. Click Ignore under the app's icon, top left. \"While on\" your task stops asking about the app until that task is done. Always stops for good; undo it in Settings, Ignored apps. In a browser it's about the site, not the whole browser."),
        .init(id: "tutorial.queue", category: .general, title: "Up next is your queue",
              body: "Finish what you're on and the top of Up next comes back up. Drag a row to change the order. Hover a row and click its check to mark it done without switching to it, for the things you finished on the side."),
        .init(id: "tutorial.later", category: .general, title: "Later",
              body: "Not everything on Up next has to happen today. Hover a row and click Later: it leaves Up next and goes to your to-do app's Inbox, so it isn't lost. Later shows once a to-do app is connected in Settings, To-do list. It's on here for practice."),
        .init(id: "tutorial.todo", category: .general, title: "Add from your to-do list",
              body: "Connect Todoist in Settings, To-do list, and today's tasks show under Up next. Click one to put it at the end of the queue. Finish it here and it's checked off in Todoist too. These are samples."),
        .init(id: "tutorial.auto", category: .general, title: "It can take you back",
              body: "In real use you don't even click: open a window you used for something on Up next and the check-in says \"Back to\" it, with a green bar. When it runs out you're on it. Esc stops it from any app."),
        .init(id: "tutorial.distracted", category: .general, title: "Distracted 🌀",
              body: "Feeds and videos aren't a task. Hit the 🌀 beside the bar (⌘S) and pick since when: that time comes off your task. Sites on your list get \"You seem distracted\" on their own."),
        .init(id: "tutorial.done", category: .general, title: "Finish it",
              body: "Click the circle beside your task. It's done, and the next thing on Up next comes up."),
        .init(id: "tutorial.ai", category: .general, title: "Free and AI",
              body: "Everything so far runs on rules: window titles, your answers, your Distracted list. With AI on, Sidetrack also reads the screen at check-ins, so it can name new work, take you back, stay quiet when it's the same task, and spot distractions that aren't on the list. Screenshots go to the model only while AI is on."),
        .init(id: "general.shortcut", category: .general, title: "Shortcut from anywhere",
              body: "One key for both ways of answering. Tap it to open the panel (or take the keyboard for the check-in that's up) and type. Hold it to talk: a waveform shows what the mic hears, and letting go submits. Click the button, then press the keys you want. It needs at least one of ⌃, ⌥ or ⌘."),
        .init(id: "general.menubar-task", category: .general, title: "Task name in the menu bar",
              body: "Shows the name of the task you're on next to the icon, cut to the length you set. Off by default: a notched MacBook has little room right of the notch, and macOS hides a menu bar item that doesn't fit. If the icon disappears, turn this off or shorten it."),
        .init(id: "general.menubar-time", category: .general, title: "Time in the menu bar",
              body: "Shows today's time on the current task next to the icon. Turn it off for just the icon, which also saves room on a notched MacBook."),
        .init(id: "general.menubar-jumped", category: .general, title: "Jumped-from count in the menu bar",
              body: "A +2 next to the icon while you have two things you jumped away from. With no task, the count shows on its own as before."),
        .init(id: "general.numbers", category: .general, title: "Today's numbers in the panel",
              body: "Focused, done, jumps, longest stretch, off task and distracted, in a row near the bottom of the panel. The dashboard always has them."),
        .init(id: "general.dock", category: .general, title: "Show in the Dock",
              body: "A live Dock icon with the time on your task and a badge for how many things you jumped from. Right-click it for Done, your other tasks, the dashboard and settings."),
        .init(id: "general.login", category: .general, title: "Open at login",
              body: "Starts Sidetrack when you log in, so tracking picks up without you thinking about it."),
        .init(id: "general.data", category: .general, title: "Your data",
              body: "Everything stays on this Mac in one file, state.json, in the data folder. The debug log sits next to it and contains window titles, so it never leaves the Mac unless you attach it to feedback."),

        // Check-ins
        .init(id: "checkins.overview", category: .checkIns, title: "What a check-in is",
              body: "When you stay in a window that isn't part of your current task, Sidetrack shows what you're on under \"Currently\", in a gray box, with what's up next below. Answer with a click, Return, a number key, or your voice. Unanswered, nothing counts toward your task."),
        .init(id: "checkins.still-on", category: .checkIns, title: "Keep going",
              body: "Click your task's gray box (or press Return) to say you're still on it. This window counts from when you got here, and Sidetrack won't ask about it again. Right-click the box to count every window of the app, or in a browser every page of the site, like all of github.com."),
        .init(id: "checkins.finished", category: .checkIns, title: "Done",
              body: "Click the circle next to your task's gray box, like checking off a to-do. It's marked done and the first thing up next takes over, with its app in front. A small blue block under the menu bar icon says \"Now on\" that task, with where you left off, and goes away on its own. The same block shows whenever another task takes over: you click one in Up next, or start something new. Click the block to open the panel, ✕ or esc to dismiss it. The Going back seconds set how long it stays; 0 turns it off."),
        .init(id: "checkins.switch", category: .checkIns, title: "Up next",
              body: "What you jumped away from. Click one to switch to it; your current task goes on the list, so nothing is lost. Hover a row for a check that marks it done without switching. Drag a row up or down to set the order. A task you leave after that goes back on top; one you add from your to-do list joins the end."),
        .init(id: "checkins.looks-new", category: .checkIns, title: "The bar's guess",
              body: "The bar under the panel offers the AI's guess at what you moved onto: \"Back on Website fixes?\" when the window looks like something on Up next, or a name for something new. Return or the check takes it, and your current task goes on Up next. Tab puts a new task's name in the bar to fix it first. The ✕ says no, and the bar goes back to asking. Or just type what it is. Opening the panel yourself in a window no task owns reads the screen for a guess too."),
        .init(id: "checkins.auto-back", category: .checkIns, title: "Back to a task",
              body: "When you settle in a window you already worked in for something on Up next, or the AI is sure that's what you went back to, a small block under the menu bar icon says \"Back to\" that task with a green bar running down. When it runs out, it's your task again, counted from when you got there, and what you were on goes on Up next. Press esc (from any app) or its ✕ to stay on your current task: it closes and leaves that window alone for a while. Click the block, or tap the shortcut, to stop the bar and answer yourself in the full panel. Switching to another window also stops it. It still just asks when more than one task claims the window, when a task only counts the whole app, when the window is only titled with the app's name (like Claude or WhatsApp, where every window looks the same), or when the AI isn't sure. Set the seconds here; 0 always asks."),
        .init(id: "checkins.sleep", category: .checkIns, title: "Sleep",
              body: "The moon at the bottom of the panel quiets Sidetrack: no check-ins and no screen reads until the time runs out. A click sleeps for the length set here; the small arrow beside it has 30 minutes, 1 hour, 2 hours and the rest of today. While asleep the menu bar shows a moon, the panel says until when, and Wake up ends it. Your task's clock still runs in its own windows. The Dock menu has Sleep too. Or hold the shortcut and say \"sleep for an hour\", \"snooze for the rest of the day\" or \"wake up\"."),
        .init(id: "checkins.sleep-default", category: .checkIns, title: "Default sleep length",
              body: "How long a plain click on the moon quiets Sidetrack. The others are always one click away in its menu."),
        .init(id: "checkins.new-task", category: .checkIns, title: "Something new",
              body: "Type in the bar under the panel and press Return to start it now; your current task goes on the jumped-from list. With no check-in up, the list button adds it for later without switching."),
        .init(id: "checkins.glance", category: .checkIns, title: "Closing a check-in",
              body: "The ✕, or esc from any app, means carry on: nothing changes, and Sidetrack stops asking about this window for a while. A check-in that popped up on its own takes esc even when another app has the keyboard, once; a panel you opened yourself closes on esc as usual."),
        .init(id: "checkins.ignore", category: .checkIns, title: "Ignore",
              body: "Under the app's icon. \"While on\" your task stops asking about this app only while that task is your task; finish it and Sidetrack asks again. \"Always\" never asks about the app. In a browser, both are about the site you're on (youtube.com), not the whole browser. Undo either under Ignored apps."),
        .init(id: "checkins.settle", category: .checkIns, title: "Wait before asking",
              body: "How long you have to stay somewhere new before a check-in pops up. Shorter catches more jumps; longer leaves quick looks alone."),
        .init(id: "checkins.glance-minutes", category: .checkIns, title: "Quiet after closing",
              body: "After ✕ or esc on a check-in that popped up, Sidetrack doesn't ask about that window again for this long."),
        .init(id: "checkins.no-task", category: .checkIns, title: "Asking with no task",
              body: "When you aren't tracking anything, Sidetrack asks what you're on at most this often."),
        .init(id: "checkins.click-away", category: .checkIns, title: "Close on a click elsewhere",
              body: "A panel you opened from the icon or the shortcut closes when you click in another app. A check-in that popped up on its own always waits for an answer."),

        // Distracted
        .init(id: "distracted.overview", category: .distracted, title: "Distracted",
              body: "Time that went on feeds, videos, shopping or personal chat instead of your task. Moving on to other real work is a new task, not this. Marking Distracted takes that time off your task and adds it to today's Distracted minutes. For now it only knows the list below and what the AI sees; it will get smarter."),
        .init(id: "distracted.button", category: .distracted, title: "The 🌀 button",
              body: "The 🌀 circle beside the bar under the panel (⌘S): distracted? Pick since when: since you left your task, or further back if you only noticed now. That time comes off your task, counts as Distracted today, and the clock keeps running from here. Right-click it for these settings. Or hold the shortcut and say \"I got distracted for the last 20 minutes\"."),
        .init(id: "distracted.auto", category: .distracted, title: "You seem distracted",
              body: "When the AI sees something distracting while you're on a task, or the window is on your list, a small block under the menu bar icon says \"You seem distracted\" with a red bar running down. When it runs out, Distracted is marked: the time since you left your task comes off it. Press esc (from any app) or its ✕ before then and nothing is marked; it closes and leaves that window alone for a while. Click the block to answer yourself in the full panel. Switching to another window also stops it, and the clock follows wherever you went. Set the seconds here; 0 only says it looks distracting."),
        .init(id: "distracted.list", category: .distracted, title: "What counts as distracting",
              body: "Apps and sites, one per entry. A window whose app name, title or browser tab's site has one as a whole word, any case, counts as distracting at once, without waiting on the AI: \"X\" catches \"Home / X\" and x.com but not Xcode. The AI is told the list too. Only while you're on a task, and never in a window your task owns."),
        .init(id: "distracted.quiet-minutes", category: .distracted, title: "Quiet after Distracted",
              body: "After Distracted is marked, Sidetrack doesn't ask about that window again for this long."),

        // Voice
        .init(id: "voice.overview", category: .voice, title: "Talking to Sidetrack",
              body: "You can answer a check-in or name a new task by talking. Speech is turned into text on this Mac by macOS dictation."),
        .init(id: "voice.push-to-talk", category: .voice, title: "The mic button",
              body: "The same as the shortcut. Click it to type in the bar. Hold it to talk and let go when you're done."),
        .init(id: "voice.hold-submits", category: .voice, title: "Submit when I let go",
              body: "On: letting go of the shortcut or the mic submits what you said (\"still on it\", \"back to the deck\", or a new task name). Off: what you said goes in the bar and Return does it."),
        .init(id: "voice.undo", category: .voice, title: "Time to take it back",
              body: "After you let go, Sidetrack shows what it understood with a bar running down. Press esc or ✕ inside that time and nothing happens; what you said goes in the bar to fix. When the bar runs out, or you click elsewhere, it counts. 0 skips the wait."),
        .init(id: "voice.hold-delay", category: .voice, title: "Hold time",
              body: "How long you have to hold the shortcut or the mic before it listens. Anything shorter counts as a tap, which types."),
        .init(id: "voice.mode", category: .voice, title: "Voice mode",
              body: "Everything you say to a check-in is read as an answer. Sidetrack shows what it understood and does it after a short countdown unless you press esc or pick something else."),
        .init(id: "voice.auto-listen", category: .voice, title: "Listen when a check-in pops up",
              body: "Starts listening as soon as a check-in appears, so you can just answer out loud. It won't while a call or another app is using the mic."),
        .init(id: "voice.lock-in", category: .voice, title: "Countdown before acting",
              body: "In voice mode, how long Sidetrack waits after showing what it understood. Press Return to do it sooner, esc to cancel."),
        .init(id: "voice.pause", category: .voice, title: "Pause that ends an answer",
              body: "In voice mode, this much silence means you're done talking. Raise it if you get cut off mid-sentence."),
        .init(id: "voice.phrases", category: .voice, title: "Things you can say",
              body: VoiceCommand.helpText),

        // To-do list
        .init(id: "todo.overview", category: .todo, title: "Your to-do list",
              body: "Todoist holds everything you mean to do; Sidetrack only borrows from it. Connect it and the panel gets one drawer, \"Add from your to-do list\", under Up next. Nothing from Todoist shows anywhere else: not in the menu bar, not in the question."),
        .init(id: "todo.drawer", category: .todo, title: "The drawer",
              body: "Today's tasks (overdue first), with your Inbox one tab over. Click one to put it at the end of Up next; the drawer stays open so you can add a few. Close it and it stays closed until you open it again. It opens by itself only when Up next runs empty."),
        .init(id: "todo.done", category: .todo, title: "Finishing a task from Todoist",
              body: "Marking it done in Sidetrack closes it in Todoist too. A recurring task moves to its next date, as it would there. This is the only thing Sidetrack changes in Todoist without you asking."),
        .init(id: "todo.later", category: .todo, title: "Later",
              body: "Hover a row in Up next and pick Later when it isn't happening today. It leaves Sidetrack and goes to your Todoist Inbox. One that came from Todoist just leaves Sidetrack; it's still there."),
        .init(id: "todo.token", category: .todo, title: "Connecting Todoist",
              body: "When an OAuth client is configured, Sign in with Todoist opens Todoist's own page; allow Sidetrack and you're back, connected. Sidetrack never sees your password, and what it gets is kept in the macOS Keychain. Use a personal API token (Todoist Settings, Integrations, Developer) if OAuth is not configured. Sidetrack fetches your list when you open the panel, at most every few minutes."),

        // AI
        .init(id: "ai.overview", category: .ai, title: "How the AI helps",
              body: "At a check-in, or when you open the panel yourself in a window no task owns, the AI looks at a screenshot and your tasks and guesses: same task, something you jumped from, something new, or a detour. The bar under the panel offers its guess. When it's sure it's the same task, Sidetrack doesn't ask at all."),
        .init(id: "ai.screen", category: .ai, title: "Screen access",
              body: "Screen Recording lets Sidetrack read window titles and take check-in screenshots. Without it, it only sees which app is in front."),
        .init(id: "ai.enabled", category: .ai, title: "Read the screen",
              body: "Turn the AI off and check-ins still work; they just always ask, and short voice answers still work by phrase."),
        .init(id: "ai.provider", category: .ai, title: "Provider and key",
              body: "Reads go to OpenRouter with your own key, kept in the macOS Keychain. A Sidetrack account option is coming."),
        .init(id: "ai.model", category: .ai, title: "Model",
              body: "Any OpenRouter model that accepts images. Faster, cheaper models are fine for this."),
        .init(id: "ai.sure", category: .ai, title: "How sure before skipping a question",
              body: "When the AI says it's the same task with at least this much confidence, Sidetrack counts the window without asking. Higher means more questions and fewer wrong guesses."),
        .init(id: "ai.status", category: .ai, title: "AI status",
              body: "The dot at the bottom of the panel: green when reads go through, orange with the reason when they don't. Credits and key balance are shown here in Settings."),
        .init(id: "ai.pages", category: .ai, title: "Browsers and apps like Claude and Slack",
              body: "Many apps (Claude, Slack, Notion, Discord) give every window the same title, often just the app's name, so to Sidetrack every visit looked like the same window. With this on, Sidetrack reads which chat, channel or page is open and uses that instead: \"Claude · Website fixes\" rather than \"Claude · Claude\". In a browser (Chrome, Arc, Safari, Brave, Edge, Firefox and others) it reads the front tab's address, so each page is its own place even when its title changes on its own, and the AI is told which site you are on. Then going back to a chat or tab you worked in counts as going back to its task. It reads only the page's address and title, on your Mac, with no screenshot and no AI. Needs Accessibility, below."),
        .init(id: "ai.accessibility", category: .ai, title: "Accessibility access",
              body: "Accessibility lets Sidetrack read which page apps like Claude and Slack, and the front browser tab, have open. Turn it on in System Settings, Privacy & Security, Accessibility. Without it, those apps are told apart by window title only, as before. Sidetrack never clicks or types in other apps with it."),
        .init(id: "ai.privacy", category: .ai, title: "What gets sent",
              body: "A screenshot goes out only at a check-in (including opening the panel yourself in a window no task owns), and every few minutes while you stay on a task to keep its \"left off\" note current. Screenshots are never saved. Sidetrack's own windows are left out of them. Page addresses and titles read from browsers and apps like Claude are kept on your Mac, like window titles; the AI sees the title as the window's title and the address as the page open."),

        // Tracking
        .init(id: "tracking.overview", category: .tracking, title: "How time is counted",
              body: "The clock runs only while you're in a window your task owns, or one you said was part of it. Locked, asleep and away from the keyboard don't count."),
        .init(id: "tracking.focused", category: .tracking, title: "Focused",
              body: "Time today in your tasks' windows."),
        .init(id: "tracking.off-task", category: .tracking, title: "Off task",
              body: "Time at the Mac today, not away or locked, that wasn't on a task."),
        .init(id: "tracking.distracted", category: .tracking, title: "Distracted",
              body: "Time you marked Distracted today, with the 🌀 or by letting \"You seem distracted\" run out. Only marked time counts."),
        .init(id: "tracking.jumps", category: .tracking, title: "Jumps",
              body: "Leaving unfinished work for something else. Click the number in the panel for today's list."),
        .init(id: "tracking.longest", category: .tracking, title: "Longest stretch",
              body: "Your longest run on one task today. Short trips elsewhere don't break it; see the gap setting."),
        .init(id: "tracking.idle", category: .tracking, title: "Away after no input",
              body: "With no keyboard or mouse for this long, you count as away and the clock stops until you're back."),
        .init(id: "tracking.note", category: .tracking, title: "\"Left off\" note",
              body: "While you stay on a task, the AI refreshes a one-line note of where you are, shown when you come back to it. This sets how often."),
        .init(id: "tracking.stretch-gap", category: .tracking, title: "Gap that ends a stretch",
              body: "Pieces of one task split by less than this still count as one stretch for \"longest\"."),
        .init(id: "tracking.history", category: .tracking, title: "Keep history",
              body: "Finished tasks, jumps and time older than this are cleared at the start of a day. Unfinished tasks are kept and marked as carried over."),

        // Apps
        .init(id: "apps.ignored", category: .apps, title: "Ignored apps",
              body: "Apps and sites Sidetrack never asks about, and ones it skips only while a certain task is your task. In a browser, Ignore adds the site (with a globe), not the browser. Time in them isn't counted toward a task unless the task owns the window. Use Ignore under the app icon on a check-in to add one."),
    ]
}

/// An ⓘ that shows one catalog entry. An unknown id draws nothing, so a renamed entry never leaves a broken button.
struct HelpTip: View {
    let id: String
    @State private var open = false

    var body: some View {
        if let entry = Help.entry(id) {
            Button { open.toggle() } label: {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $open, arrowEdge: .trailing) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.title).font(.headline)
                    Text(entry.body).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(width: 300, alignment: .leading)
            }
        }
    }
}

/// A catalog entry's text, as the explanation under a setting.
struct HelpText: View {
    let id: String
    init(_ id: String) { self.id = id }

    var body: some View {
        if let entry = Help.entry(id) {
            Text(entry.body)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
