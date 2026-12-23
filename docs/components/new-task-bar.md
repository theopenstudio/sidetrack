# New task bar

The glass capsule that hangs just under the panel, with the 🌀 circle beside it. Code name `NewTaskBar` ([MenuView.swift](../../Sources/Sidetrack/MenuView.swift)). This is the reference for onboarding scenes and demos: what the bar is for, its parts, every state it can be in, and how to put it in each state on purpose.

## What it is for

You moved on from what you were doing. The bar asks what you moved onto, and whatever you were on gets parked on Up next so you can come back to it. Getting back to work is the app's whole point, so the bar is not a "new task" or "add to list" box. It is the Sidetracked question: **"Sidetracked? Onto what?"**

Two words, two meanings, used everywhere in the app:

| Word | Means | Where |
|---|---|---|
| **Sidetracked** | You moved onto other real work: something new, or something you jumped away from earlier. | The bar. |
| **Distracted** | Time that wasn't work: feeds, videos, shopping. It comes off your task and adds to today's Distracted count; no task is created. | The 🌀 circle, and the AI's "You seem distracted" countdown. |

## Anatomy

Left to right:

1. **Leading mark.** A blue `plus.circle.fill`, or `sparkles` while the AI is guessing or has a guess. Decorative.
2. **Question line.** The text field. Its placeholder is the question; when there's a guess, the guess sits there instead (task name in semibold).
3. **Subtext line.** Small, secondary, under the question, inside the capsule. How to answer, then what Return will do.
4. **Later button** (`text.badge.plus`, indigo). Only when no panel is up. Queues the text on Up next without switching.
5. **Talk button** (`TalkButton`, red mic). Click to type; hold to talk, let go to submit. While a guess shows, the **No button** (gray ✕) takes its place so the AI's name has room; holding the shortcut still talks.
6. **Send button** (blue, filled). An up arrow that starts what you typed, dimmed while the field is empty; a checkmark that takes the guess while one shows.
7. **🌀 circle** (`sidetrackedButton`). A separate glass circle beside the capsule, shown while the panel is up. The Distracted button: click for "since when", right-click for its settings, ⌘S.

Size: the capsule is 50pt tall. With the circle it gives up 58pt so both fit the 380pt panel width. The window around the bar is wider and taller than the capsule (`shadowRoom` 24pt each side, `tipRoom` 56pt below). That leaves room for the glass's soft shadow and the tooltips, and the window's edge never cuts the shadow into a visible box.

## States

| State | Question line | Subtext line |
|---|---|---|
| Idle, on a task | "Sidetracked? Onto what?" | "Tap ⌥⇧Space to type · hold it to talk" |
| Idle, no task | "What are you working on?" | same |
| No shortcut set | either of the above | "Type it, or hold the mic to talk" |
| Typing, on a task | what you typed | "↩ switches to it · *current task* goes on Up next" |
| Typing, no task | what you typed | "↩ starts it" |
| Listening | waveform, then the words as they are recognized ("Listening…" before any) | hidden; a hint capsule opens below the bar: "Let go to submit · esc to cancel" (hold) or "Stops when you pause · esc to cancel" (click) |
| Thinking | "Working out what you meant…" | the idle line |
| Voice result pending | the understood text | a hint below the bar with the countdown to doing it |
| Reading the screen (panel you opened, window no task owns) | the idle question, ✨ mark | "Reading your screen…" |
| Guess: back | "Back on **Website fixes**?" | "↩ yes · or type what it is" |
| Guess: new | "**Review the onboarding demo**?" | "New task · ↩ yes · ⇥ edit" |
| Guess declined (✕) | back to the idle question | the idle line |

### Where the guess comes from

`CheckInController.guess` reads the open check-in: its `resume` (a task on Up next this window belongs to, or the AI read as where you went back to) makes **back**; its `suggestion` (the AI's name when it read the screen as new work) makes **new**. Nothing else makes a guess: the AI saying "same task" or "distracted" leaves the bar asking. A check-in that pops up on its own already has its read. Opening the panel yourself in a window no task owns starts a read (`guessFromScreen`), and the guess appears when it lands, unless the panel closed or moved on first. Typing anything hides the guess; clearing the field brings it back. ✕ hides it until the next check-in (`guessDeclined`).

Inside a check-in, what you type or say answers the check-in (`controller.handle(.start(...))`). With no check-in, it starts a task (`store.start`). Either way, the current task is parked.

## Interactions

- **Return or Send:** starts what you typed, or takes the guess when the field is empty. The current task goes on Up next either way.
- **Tab** on a new-task guess: puts its name in the field to edit before starting.
- **✕:** "not that"; the bar goes back to asking.
- **Shortcut tap** (default ⌥⇧Space): opens the panel and puts the cursor in the bar. During an AI countdown, a tap stops the countdown so you can answer yourself.
- **Shortcut hold or mic hold:** talks. Releasing submits, or fills the bar instead when "hold to talk submits" is off. Esc cancels.
- **Later:** queues the text without switching.
- **🌀 click:** "Distracted from *task* since…" with time choices. **⌘S** does the same.

## Running it for a demo

Every state can be shown without clicking (see AGENTS.md):

```bash
notifyutil -p com.theopenstudio.sidetrack.snapshot.menu       # panel + bar, idle; saves menu.png
notifyutil -p com.theopenstudio.sidetrack.hotkey.down          # press the shortcut (hold it a moment to talk)
notifyutil -p com.theopenstudio.sidetrack.hotkey.up            # release: submits after a hold, types after a tap
notifyutil -p com.theopenstudio.sidetrack.snapshot.sidetrack   # the AI's "You seem distracted" countdown, closed before it marks anything
notifyutil -p com.theopenstudio.sidetrack.snapshot.back        # "Back to" the top task on Up next; the bar offers "Back on …?"
notifyutil -p com.theopenstudio.sidetrack.snapshot.guess       # a check-in that read the screen as new work; the bar offers "Review the onboarding demo?"
```

## Not built yet

- **Learning what counts as Distracted.** For now it's a fixed list in Settings.
