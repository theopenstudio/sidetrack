# Sidetrack feature registry

Every feature and micro feature Sidetrack has, listed under the component it belongs to. This is a map for builders, not user help: the explanation people read lives in the help catalog ([Help.swift](../Sources/Sidetrack/Help.swift)), linked here by entry id.
The rule: every feature or micro feature gets a row here in the same change that ships it, and its user-facing explanation goes in Help.swift, never here.

Words: **Sidetracked** means you moved onto other real work (the bar under the panel asks it). **Distracted** means time that was not work: feeds, video, shopping, personal chat (the 🌀 circle and the AI's "You seem distracted" countdown). Code still says "sidetrack" in places; identifiers are quoted as they appear in code.

Settings cells give the UserDefaults key, then the default. Where the `Prefs` property name differs from its key, both are shown.

## Watcher

Polls the front app and window, decides when you have settled somewhere, and decides what to ask. See [Watcher.swift](../Sources/Sidetrack/Watcher.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Front window polling | Reads the front app and its window title every 1.5 s and turns them into a `Place`. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift), [Support.swift](../Sources/Sidetrack/Support.swift) (`WindowInfo.front`) | - |
| Title normalization | Strips unread counts like "(3)", "Edited"/"Modified" suffixes and bullet marks, and caps titles at 140 characters, so the same work keeps one key. | - | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`WindowInfo.normalize`) | - |
| App-named window titles count as generic | A title that is empty or only the app's name ("Claude", "WhatsApp"), ignoring direction marks, says nothing about what is open, so it never auto-switches. | checkins.auto-back | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`Place.isGeneric`) | - |
| Page names in Electron apps | In Claude, Slack, Notion and Discord, reads the open page's address and title through Accessibility and uses them in place of the window title, so each chat or channel is its own place. | ai.pages, ai.accessibility | `readPages`, true | [PageInfo.swift](../Sources/Sidetrack/PageInfo.swift), [Watcher.swift](../Sources/Sidetrack/Watcher.swift), [Models.swift](../Sources/Sidetrack/Models.swift) (`Place.page`) | - |
| Browser tabs by address | In Chrome, Arc, Dia, Brave, Edge, Vivaldi, Opera, Comet, Safari, Firefox and Zen, the front tab's address is the place, so a tab whose title changes on its own stays one place. Places saved under a tab title before still match. The AI is told the page open. | ai.pages, ai.accessibility | `readPages`, true | [PageInfo.swift](../Sources/Sidetrack/PageInfo.swift) (`browsers`), [Models.swift](../Sources/Sidetrack/Models.swift) (`Place.matches`), [AIClient.swift](../Sources/Sidetrack/AIClient.swift) | - |
| Page URL and title cleanup | Drops query, fragment and trailing slashes; skips the app's own frame and blank "new" chats; strips the app name and "N new items" from page titles. | ai.pages | - | [PageInfo.swift](../Sources/Sidetrack/PageInfo.swift) (`pageURL`, `cleanTitle`) | - |
| Page address in the log | The "at" line in the debug log carries the page address when one was read, so a place that changes without its title changing can be traced. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Settle before asking | A check-in only comes after you stay in a new place this long. | checkins.settle | `settleSeconds`, 20 s | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Task owns the window | A window a task was worked in, or any window of a whole-app rule, counts without asking; coming back to it closes any open question. | tracking.overview | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`FocusTask.owns`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Neutral system surfaces | Dock, Spotlight, Notification Center, Control Center and similar never ask and never start or stop the clock. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`neutral`) | - |
| Away apps | Login window, screen saver and SecurityAgent in front count as away. | tracking.overview | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`awayApps`) | - |
| Locked, asleep, screen off | Lock, sleep and screen sleep notifications mark you away at once; a tick gap over 30 s is treated as the Mac having slept. | tracking.overview | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Idle detection | No keyboard or mouse input for this long counts as away, backdated to the last input. | tracking.idle | `idleMinutes`, 5 min | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`secondsIdle`), [Store.swift](../Sources/Sidetrack/Store.swift) (`setIdle`) | - |
| Asking with no task | With no current task, asks what you are on at most this often. | checkins.no-task | `noTaskAskMinutes`, 10 min | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Distracting list match | On a task, a window on the Distracted list raises "You seem distracted" without waiting on the AI; a window the task owns never does. | distracted.list | `distracting`, X, Twitter, Instagram, TikTok, Facebook, Reddit, YouTube | [Watcher.swift](../Sources/Sidetrack/Watcher.swift), [Models.swift](../Sources/Sidetrack/Models.swift) (`Distracting`) | - |
| Plain check-in without AI | When the AI is off or not ready, the check-in still comes, it just always asks. | ai.enabled | `aiEnabled`, true | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Drop stale reads | An AI read that comes back after you moved on is thrown away. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`settle`) | - |
| Never swap a question being answered | A new check-in does not replace one you are typing, talking or counting down in. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`ask`), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`busy`) | - |
| Window switch count | Counts every app, window or tab change per day for the dashboard. | - | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`recordSwitch`) | - |
| Periodic save | Writes state at least once a minute even when nothing changed. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift), [Store.swift](../Sources/Sidetrack/Store.swift) (`heartbeat`) | - |

## Check-in panel

The one panel that drops from the menu bar icon: a check-in that popped up and the panel you opened yourself are the same view. See [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) and [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| One panel | The icon opens the same panel a check-in pops up in, with Up next, the to-do drawer, today's numbers and the footer under it. Clicking the icon while a check-in that popped up on its own is showing does what esc does (take back a countdown, stop listening, else close it); on a panel you opened, it closes it. | general.panel | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`PanelView`), [MenuView.swift](../Sources/Sidetrack/MenuView.swift) | - |
| Check-in pops up | Shows "Currently" with your task, what the AI or the window says you are on, and Up next; unanswered, nothing counts toward the task. | checkins.overview | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`CheckInView`) | - |
| "Now:" line | Under the header, what the AI saw, or the app and window title. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`subline`) | - |
| Keep going | Click the task's gray box or press Return: this window joins the task, counted from when you arrived. | checkins.still-on | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`.same`), [Store.swift](../Sources/Sidetrack/Store.swift) (`claim`) | - |
| Whole app counts | Right-click the task's gray box to let every window of the app count for the task. | checkins.still-on | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`wholeApp`), [Models.swift](../Sources/Sidetrack/Models.swift) (`wholeApps`) | - |
| Per site in browsers | In a browser, "counts for", Ignore (While on and Always), the dashboard's Whole site and the voice answers cover the site ("site:youtube.com", any browser), not the browser. A browser saved whole before still covers all its tabs. Sites show with a globe in Settings and the dashboard. | checkins.still-on, checkins.ignore, apps.ignored | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`Place.scope`, `isIn`), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift), [VoiceCommands.swift](../Sources/Sidetrack/VoiceCommands.swift) | - |
| Full task name | The current task's name shows in full, on two lines when needed. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`TaskChip`) | - |
| Done circle | The circle beside the task marks it done, flashes a check, and brings up the next task on Up next, announced by the Now on mini block (see Countdowns). | checkins.finished | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`currentTask`, `handle`) | - |
| Looks like something new | When the AI reads new work, its name shows in a blue card; click or Return starts it, right-click puts the name in the bar to fix. | checkins.looks-new | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`looksNew`, `editSuggestion`) | - |
| Close ✕ (esc) | Every check-in's way out, the ✕ top right. On a popped-up one it means carry on: closes it and leaves that window alone for a while. A panel you opened closes without the quiet time. | checkins.glance | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`.glance`, `escape`) | - |
| Quiet after closing | After ✕ or esc on a popped-up check-in, that window is not asked about for this long. | checkins.glance-minutes | `glanceMinutes`, 15 min | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift), [Store.swift](../Sources/Sidetrack/Store.swift) (`snoozed`) | - |
| Ignore choice | Under the app icon: "While on" the task (⌘I) or "Always" (⇧⌘I). | checkins.ignore | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`ignoreChoice`) | - |
| "Looks distracting" hint | When the AI or the list says distracting, a line points at the 🌀 circle. | distracted.auto | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`quickActions`) | - |
| Number keys | 1 to 9 pick the answers in on-screen order while the field is empty. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`options`, `handleKey`) | - |
| Return does the primary answer | With nothing typed, Return does the highlighted answer: back to a task, start the AI's name, or keep going. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`primary`) | - |
| Close on a click elsewhere | A panel you opened closes on a click in another app; a popped-up check-in waits. An answer in its last seconds goes through instead. | checkins.click-away | `closeOnClickAway`, true | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`clickMonitor`) | - |
| Takes the keyboard without stealing focus | The panel is a non-activating panel; the keyboard goes to the bar under it. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`SidetrackPanel`) | - |
| Folds away for other windows | Opening Settings or the dashboard closes a panel you opened; a waiting check-in stays. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`hide`), [Support.swift](../Sources/Sidetrack/Support.swift) (`Windows`) | - |
| Panel tooltips | Hover hints drawn by the panel itself, since macOS only shows tooltips for the active app. | - | - | [Glass.swift](../Sources/Sidetrack/Glass.swift) (`Tip`, `tip`, `tipLayer`) | - |
| Liquid Glass look | `NSGlassEffectView` behind the panel on macOS 26, the menu material before; `Pane`, `RoundButton`, `Bubble`, `Tint`. | - | - | [Glass.swift](../Sources/Sidetrack/Glass.swift), [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |

## Countdowns

Sidetrack's own answers that run down a bar and happen unless you stop them. All three share one countdown (`PendingAnswer.auto`) and show as the mini block, a small window under the menu bar icon instead of the full panel. Spec: [mini-block.md](components/mini-block.md). See [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) and [MiniBlock.swift](../Sources/Sidetrack/MiniBlock.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| You seem distracted | When the AI or the Distracted list says distracting while on a task, a red bar runs down and then marks Distracted since you left the task. 0 only says so. | distracted.auto | `autoSidetrackSeconds` (`Prefs.autoDistractedSeconds`), 5 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`show`, `countDown`) | - |
| Back to a task | Settled in a window you worked in for a task on Up next, or the AI is sure you went back, a green "Back to" bar runs down and then switches to it, counted from arrival. 0 always asks. | checkins.auto-back | `autoResumeSeconds`, 5 s | [Models.swift](../Sources/Sidetrack/Models.swift) (`FocusTask.backTo`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) | - |
| Now on | Whenever a task replaces the current one (Done and the next one comes up, another task clicked in Up next, the Dock menu or the dashboard, something new started), the switch happens at once and a blue "Now on *task*" block shows it, with its note or how many are on Up next, then goes away on its bar. Not shown for a "Back to" countdown ending, or at 0. Switching windows doesn't close it. | checkins.finished | `autoResumeSeconds`, 5 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`swap`, `taskTookOver`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Mini block | The countdown on its own under the icon: what happens, the bar, a check to do it now, ✕ for esc. The full panel stays shut. | distracted.auto, checkins.auto-back, checkins.finished | - | [MiniBlock.swift](../Sources/Sidetrack/MiniBlock.swift), [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`relayout`) | - |
| Click to open | Clicking the mini block stops the bar and opens the full panel with the same question, to answer yourself. | checkins.auto-back | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`expand`) | - |
| Back to only when sure | Still asks when two tasks claim the window, when only a whole-app rule matches, when the title is generic, or when the AI is not sure. | checkins.auto-back | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`FocusTask.backTo`) | - |
| Esc grabbed system-wide | While a popped-up check-in shows, esc is registered as a global hotkey so it works from any app; released on close and while the feedback box has the keyboard. | checkins.glance | - | [HotKey.swift](../Sources/Sidetrack/HotKey.swift) (`grabEscape`, `releaseEscape`), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`syncEscape`) | - |
| Esc cancels a countdown | Esc or ✕ during a countdown closes it and does nothing; Distracted and Back to also quiet that window. | distracted.auto, checkins.auto-back | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`escape`) | - |
| Tap the shortcut to answer yourself | A shortcut tap stops the bar and opens the full panel with the question, like clicking the mini block. | checkins.auto-back | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`hotKeyUp`, `cancelPending`) | - |
| Switching windows stops it | Moving to another window during a countdown closes the check-in. | distracted.auto | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Not on manual panels | Distracted and Back to never start in a panel you opened yourself. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`show`) | - |

## Up next

What you jumped away from, in the check-in and below it. See [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`UpNextList`) and [MenuView.swift](../Sources/Sidetrack/MenuView.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Up next list | Parked tasks with where you left off; click one to switch to it and bring its app forward. The current task goes on the list. | checkins.switch | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`upNext`), [Store.swift](../Sources/Sidetrack/Store.swift) (`resume`) | - |
| Pinned row for this window | The task this window belongs to sits first, marked "this window belongs to it", and switching to it claims the window. | checkins.switch | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`upNext`) | - |
| Mark done without switching | Hover a row for a check that marks it done; the check-in stays open. | checkins.switch | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`completeQueued`) | - |
| Drag to reorder | Drag a row up or down; the others slide aside and the order sticks. | checkins.switch | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`UpNextList`), [Models.swift](../Sources/Sidetrack/Models.swift) (`queueRank`, `upNextBefore`), [Store.swift](../Sources/Sidetrack/Store.swift) (`reorderUpNext`) | - |
| Order rules | What you just left goes on top; one added from the to-do list joins the end; Done takes the first row. | checkins.switch | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`upNextBefore`, `parkCurrent`), [Store.swift](../Sources/Sidetrack/Store.swift) (`queue`) | - |
| Row hover hints | Later and the check fill and show a pointing hand on hover; the row's own hint steps aside over them. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) | - |
| Header hover hints | Ignore's purple wash darkens and grows, and the done circle beside your task turns into a green check, both with a pointing hand, so they read as clickable. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`header`, `currentTask`), [Glass.swift](../Sources/Sidetrack/Glass.swift) (`RoundButton.highlighted`) | - |
| More you jumped from | Below the check-in, parked tasks it does not show; five rows, then it scrolls. Right-click a row to drop it. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`jumpedFrom`, `ParkedRow`) | - |
| Carried over mark | An orange arrow on a task carried over from an earlier day. | tracking.history | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`ParkedRow`), [Store.swift](../Sources/Sidetrack/Store.swift) (`rollDayIfNeeded`) | - |
| Later | Hover a row for Later: off Up next and into the Todoist Inbox; one from Todoist just leaves. Only with Todoist connected. | todo.later | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`later`), [Store.swift](../Sources/Sidetrack/Store.swift) (`later`) | - |

## New task bar

The glass capsule under the panel that asks "Sidetracked? Onto what?". Full spec: [docs/components/new-task-bar.md](components/new-task-bar.md). Code: `NewTaskBar` in [MenuView.swift](../Sources/Sidetrack/MenuView.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Sidetracked question | Type what you moved onto and press Return: it starts, and the current task goes on Up next. Inside a check-in it answers the check-in. | checkins.new-task | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`NewTaskBar.start`) | - |
| Question line | "Sidetracked? Onto what?" on a task, "What are you working on?" with none. | checkins.new-task | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) | - |
| Subtext line | How to answer ("Tap ⌥⇧Space to type · hold it to talk"), then what Return will do once you type. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) | - |
| Later button | With no check-in up, queues the text on Up next without switching. | checkins.new-task | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift), [Store.swift](../Sources/Sidetrack/Store.swift) (`queue`) | - |
| Talk button | The red mic: click to type, hold to talk. | voice.push-to-talk | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`TalkButton`) | - |
| Readable backing | A fill that follows the system appearance, so the text never sits dark on dark glass. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`readableBacking`) | - |
| Shadow and tooltip room | The bar's window is larger than the capsule (`shadowRoom`, `tipRoom`) so the glass shadow is not cut off and hints open below. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift), [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`relayout`) | - |
| AI's guess in the bar (in progress) | While the field is empty, offers the AI's guess ("Something new: …?") to accept or type over. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`guess`), [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`snapshot.guess`) | - |

## Distracted

Marking time that was not work. The countdown is under Countdowns. See [Store.swift](../Sources/Sidetrack/Store.swift) (`distracted(since:)`).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Marking Distracted | Takes the time since a point off the task, adds it to today's Distracted count (never twice, never before midnight), and the clock keeps running. | distracted.overview | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`distracted`), [Models.swift](../Sources/Sidetrack/Models.swift) (`Snapshot.distracted`, `distractedThrough`) | - |
| 🌀 circle | Beside the bar: click (or ⌘S) to pick since when; right-click opens Distracted settings. | distracted.button | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`sidetrackedButton`), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`pickDistracted`) | - |
| Since when | Since you left the task, or 5, 15, 30 or 60 minutes back when those reach further. | distracted.button | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`distractedSince`, `leftTask`) | - |
| Distracted list | Apps and sites matched as whole words in the app name, title or a browser tab's site, any case; edited in Settings and also sent to the AI. | distracted.list | `distracting`, X, Twitter, Instagram, TikTok, Facebook, Reddit, YouTube | [Models.swift](../Sources/Sidetrack/Models.swift) (`Distracting`), [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift), [AIClient.swift](../Sources/Sidetrack/AIClient.swift) | - |
| Quiet after Distracted | After Distracted is marked, that window is not asked about for this long. | distracted.quiet-minutes | `sidetrackMinutes` (`Prefs.distractedQuietMinutes`), 30 min | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`.distracted`) | - |

## Voice and shortcut

One system-wide key: tap types, hold talks. See [HotKey.swift](../Sources/Sidetrack/HotKey.swift), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift), [Voice.swift](../Sources/Sidetrack/Voice.swift), [VoiceCommands.swift](../Sources/Sidetrack/VoiceCommands.swift), [Dictation.swift](../Sources/Sidetrack/Dictation.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Shortcut from anywhere | Carbon hotkey reporting press and release: tap opens the panel to type, hold talks. | general.shortcut | `hotKeyCode`/`hotKeyMods`/`hotKeyLabel` (`Prefs.shortcut`), ⌥⇧Space | [HotKey.swift](../Sources/Sidetrack/HotKey.swift), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`hotKeyDown`, `hotKeyUp`) | - |
| Shortcut off | The shortcut can be turned off. | general.shortcut | `hotKeyOff`, false | [Support.swift](../Sources/Sidetrack/Support.swift) (`Prefs.shortcut`) | - |
| Shortcut recorder and picker | Click and press keys (needs ⌃, ⌥ or ⌘, or an F key), or pick from lists when another app owns the keys. | general.shortcut | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`ShortcutRecorder`) | - |
| Stuck key cap | A hold is ended after 45 s so the mic is never left open. | - | - | [HotKey.swift](../Sources/Sidetrack/HotKey.swift) (`watchdogStart`) | - |
| Hold time | How long a press must last to count as a hold rather than a tap. | voice.hold-delay | `holdDelay`, 0.25 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`hotKeyDown`) | - |
| Submit when I let go | Letting go acts on what you said; off, it only fills the bar. | voice.hold-submits | `holdToTalkSubmits`, true | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`beginHold`) | - |
| Time to take it back | After letting go, a bar runs down with what was understood; esc or ✕ puts the words in the bar instead. 0 skips the wait. | voice.undo | `undoSeconds`, 5 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`propose`, `cancelPending`) | - |
| Live waveform | The bar shows mic loudness and the words as they are recognized, with "Let go to submit · esc to cancel" under it. | voice.push-to-talk | - | [Waveform.swift](../Sources/Sidetrack/Waveform.swift) (`VoiceMeter`, `Waveform`), [Dictation.swift](../Sources/Sidetrack/Dictation.swift) | - |
| On-device dictation | macOS speech recognition turns speech into text, and waits for the last words on release. | voice.overview | - | [Dictation.swift](../Sources/Sidetrack/Dictation.swift) | - |
| Permission prompt | If the mic or Speech Recognition is off for Sidetrack, says so and opens that System Settings pane once per launch. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`openPrivacyPane`) | - |
| Voice mode | Everything said to a check-in is read as an answer and done after a short countdown. Off by default. | voice.mode | `voiceMode`, false | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`listen`, `heard`) | - |
| Listen when a check-in pops up | Starts the mic as a check-in appears, unless a call or another app has the mic; stops after 6 s of nothing. | voice.auto-listen | `voiceAutoListen`, false | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`show`), [Voice.swift](../Sources/Sidetrack/Voice.swift) (`Microphone.busyElsewhere`) | - |
| Countdown before acting | In voice mode, how long the understood answer waits; Return does it sooner. | voice.lock-in | `lockInSeconds`, 3 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`propose`) | - |
| Pause that ends an answer | In voice mode, this much silence ends what you are saying. | voice.pause | `voicePauseSeconds`, 1.4 s | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`waitForQuiet`) | - |
| Things you can say | One list of spoken answers (same, same_app, done, resume, new, distracted, glance, ignore_for_now, ignore_app, sleep, wake) read by the matcher, the AI and Help. | voice.phrases | - | [VoiceCommands.swift](../Sources/Sidetrack/VoiceCommands.swift) (`VoiceCommand.all`), [Voice.swift](../Sources/Sidetrack/Voice.swift) (`VoiceIntent.parse`) | - |
| AI reads unclear speech | Phrases are matched on the Mac first; the rest goes to the AI as text only, with only the answers this check-in offers. | voice.overview | - | [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`interpret`), [Voice.swift](../Sources/Sidetrack/Voice.swift) (`VoiceIntent.answer`) | - |
| Task name from a sentence | "Um, now I'm going to work out" becomes "Work out"; the full sentence is kept as the task's note. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`taskName(from:)`, `fallback`) | - |
| Unknown phrase becomes a task | Letting go with something no command matches starts it as a new task, with the take-back seconds. | - | - | [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`fallback`) | - |
| Name matching for "back to" | Spoken words find the Up next task that best matches, prefixes included ("the deck" finds "Acme pitch deck"). | - | - | [Voice.swift](../Sources/Sidetrack/Voice.swift) | - |

## Sleep

Quieting Sidetrack for a while. See [Store.swift](../Sources/Sidetrack/Store.swift) (`sleep`, `wake`) and [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`SleepButton`, `SleepBanner`).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Sleep | The moon in the footer stops check-ins and screen reads until a time; the task's clock still runs in its own windows. | checkins.sleep | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`SleepButton`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Default sleep length | How long a plain click on the moon sleeps. | checkins.sleep-default | `sleepDefault`, halfHour (30 min) | [Support.swift](../Sources/Sidetrack/Support.swift) (`SleepLength`) | - |
| Sleep lengths | The arrow beside the moon has 30 minutes, 1 hour, 2 hours and the rest of today. | checkins.sleep | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`SleepButton`), [Support.swift](../Sources/Sidetrack/Support.swift) (`SleepLength`) | - |
| Asleep state | Menu bar shows a moon; the panel shows "Sleeping until …" with Wake up. | checkins.sleep | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`SleepBanner`), [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`refreshIcon`) | - |
| Sleep lasts across relaunches | The end time is kept in UserDefaults. | checkins.sleep | `sleepUntil`, unset | [Store.swift](../Sources/Sidetrack/Store.swift) (`sleepUntil`) | - |
| Fresh look on waking | When sleep ends, the current window is treated as just arrived. | - | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`wasAsleep`) | - |
| Sleep and wake by voice | "Sleep for an hour", "snooze for the rest of the day", "wake up"; wake is matched first so it never becomes a task. | checkins.sleep, voice.phrases | - | [VoiceCommands.swift](../Sources/Sidetrack/VoiceCommands.swift), [Voice.swift](../Sources/Sidetrack/Voice.swift) | - |

## Ignored apps

Apps Sidetrack does not ask about. See [Store.swift](../Sources/Sidetrack/Store.swift) (`ignore`, `ignoreForNow`).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Ignore always | Never ask about this app. | checkins.ignore, apps.ignored | - (state.json `ignoredBundles`) | [Store.swift](../Sources/Sidetrack/Store.swift) (`ignore`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Ignore while on a task | Do not ask about this app while a task is current; goes when the task is done or dropped. | checkins.ignore, apps.ignored | - (state.json `FocusTask.ignoredApps`) | [Store.swift](../Sources/Sidetrack/Store.swift) (`ignoreForNow`), [Models.swift](../Sources/Sidetrack/Models.swift) (`ignores`) | - |
| Ignored apps page | Settings lists both kinds, with undo for each. | apps.ignored | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`IgnoredAppsSettings`) | - |

## Todoist

Todoist as the long list behind Up next. See [Todoist.swift](../Sources/Sidetrack/Todoist.swift) and `TodoDrawer` in [MenuView.swift](../Sources/Sidetrack/MenuView.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| To-do drawer | "Add from your to-do list" under Up next: Today (overdue first) and the Inbox tab; a click adds a task to the end of Up next and the drawer stays open. | todo.overview, todo.drawer | `todoTab`, today | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`TodoDrawer`, `TodoRow`), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`queue`) | - |
| Drawer stays as you left it | Open or shut sticks; shut shows "N today". It opens by itself only when Up next runs empty. | todo.drawer | `todoDrawerOpen`, true | [MenuView.swift](../Sources/Sidetrack/MenuView.swift), [Store.swift](../Sources/Sidetrack/Store.swift) (`mutate`) | - |
| Todoist on or off | Turns the drawer, closing and Later on or off. | todo.overview | `todoistEnabled`, true | [Support.swift](../Sources/Sidetrack/Support.swift), [MenuView.swift](../Sources/Sidetrack/MenuView.swift) | - |
| Sign in with Todoist | When OAuth is configured, uses PKCE and no client secret; the server only hosts the client description and bounces the answer to `sidetrack://todoist`. Tokens renew on their own. | todo.token | - | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) (`signIn`), [server/oauth/todoist.example.json](../server/oauth/todoist.example.json), [server/api/todoist-callback.js](../server/api/todoist-callback.js) | - |
| API token instead | Paste a personal token; Disconnect clears either kind. Kept in the Keychain. | todo.token | - (Keychain `todoist-token`, `todoist-refresh`) | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) (`saveToken`, `disconnect`) | - |
| Fetch on open | Fetches when the panel opens, at most every 3 minutes; if Todoist can't be reached the drawer just doesn't show. | todo.token | - | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) (`refresh`, `freshFor`) | - |
| Refetch after a write | After Later, done or reopen, fetches again while the old list stays up. | - | - | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) | - |
| Done closes it in Todoist | Finishing a linked task closes it there (recurring moves to its next date); reopening reopens it. | todo.done | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`complete`, `reopen`), [Todoist.swift](../Sources/Sidetrack/Todoist.swift) (`close`, `reopen`) | - |
| Later to Inbox | A task not from Todoist goes to the Todoist Inbox. | todo.later | - | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) (`addToInbox`) | - |
| Task link | Tasks carry an optional link to their twin in another app; a linked task is never added twice. | - | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`TaskLink`), [Store.swift](../Sources/Sidetrack/Store.swift) (`queue`, `linked`) | - |
| Markdown links in names | Keeps a link's words and drops its URL. | - | - | [Todoist.swift](../Sources/Sidetrack/Todoist.swift) | - |

## AI reads

Screenshot plus task context to the chosen provider, back as a verdict (same, parked, new, break). See [AIClient.swift](../Sources/Sidetrack/AIClient.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Screen read at check-ins | Sends a screenshot and your tasks; gets back same, a parked task, something new, or a detour. | ai.overview | `aiEnabled`, true | [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`read`), [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`decide`) | - |
| Skip the question when sure | A "same" verdict at or above the threshold counts the window without asking. | ai.sure | `aiSureThreshold`, 0.75 | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`decide`), [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`AIRead.sure`) | - |
| Only new work gets a name | The AI's task name is used only for a "new" verdict, so it does not duplicate a task you have. | checkins.looks-new | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`decide`) | - |
| Screen access | Screen Recording gives window titles and screenshots; without it only the front app is known. First run asks for it. | ai.screen | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`Capture`), [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift) | - |
| Accessibility access | Needed to read page names in Electron apps and browser tabs; Settings has Grant access and Check again. | ai.accessibility | - | [PageInfo.swift](../Sources/Sidetrack/PageInfo.swift) (`isTrusted`, `request`), [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) | - |
| Screenshot shape | JPEG of the front window's display, 1440 px wide, Sidetrack's own windows left out, never saved. | ai.privacy | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`Capture.screenshotJPEG`) | - |
| What gets sent | A screenshot only at a check-in and for the "left off" note. | ai.privacy | - | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) | - |
| Provider and key | OpenRouter with your own key in the Keychain; the `sidetrack` provider (own server) is not built yet. | ai.provider | `provider`, openRouter; `serverURL`, empty | [Support.swift](../Sources/Sidetrack/Support.swift) (`AIProvider`, `Keychain`), [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`route`) | - |
| Key migration | A key in the old `openrouter.key` file moves to the Keychain; `OPENROUTER_API_KEY` in the environment is a last fallback. | - | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`migrateKeyFile`) | - |
| Model | Any OpenRouter model that takes images. | ai.model | `model`, anthropic/claude-haiku-5.5 | [Support.swift](../Sources/Sidetrack/Support.swift) (`Prefs.model`) | - |
| Small requests | Reads reserve 600 tokens and ask for low reasoning effort. | - | - | [AIClient.swift](../Sources/Sidetrack/AIClient.swift) | - |
| Distracted list in the prompt | The prompt is built per read and names the Distracted list. | distracted.list | - | [AIClient.swift](../Sources/Sidetrack/AIClient.swift) | - |
| AI status and health check | Checks key limit and balance at launch, every 10 minutes, on saving a key or switching provider, and after a failed read; a green or orange dot in the footer and Settings. | ai.status | - | [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`checkHealth`, `AIHealth`), [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`AIStatusRow`) | - |
| Test on current screen | A Settings button that runs one read on the current screen. | ai.enabled | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`test`) | - |

## Time tracking and numbers

The clock and today's numbers. See [Store.swift](../Sources/Sidetrack/Store.swift) and [DashboardView.swift](../Sources/Sidetrack/DashboardView.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Honest clock | Runs only with a task, not away, and in a window the task owns or you said is part of it. | tracking.overview | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`refreshClock`, `setOnTask`) | - |
| Count from arrival | Saying a window is part of the task, or switching to one from a check-in, counts from when you got there. | tracking.overview | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`claim`) | - |
| Focused | Time today in your tasks' windows. | tracking.focused | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`focusToday`) | - |
| Off task | Time at the Mac, not away, that was not on a task. | tracking.off-task | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`offTaskToday`, `addActive`) | - |
| Distracted count | Time marked Distracted today. | tracking.distracted | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`distractedToday`) | - |
| Jumps and jump log | Leaving unfinished work for something else; click the number for today's list. | tracking.jumps | - | [Models.swift](../Sources/Sidetrack/Models.swift) (`Jump`), [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`JumpLog`) | - |
| Longest stretch | Longest run on one task; pieces split by a short gap join up. | tracking.longest, tracking.stretch-gap | `stretchGapMinutes`, 2 min | [Store.swift](../Sources/Sidetrack/Store.swift) (`longestToday`) | - |
| "Left off" note | While you stay on a task, the AI refreshes a one-line note shown on its Up next row. | tracking.note | `summaryMinutes`, 5 min | [Watcher.swift](../Sources/Sidetrack/Watcher.swift) (`refreshNote`) | - |
| Today's numbers in the panel | Focused, done, jumps, longest, off task and distracted in a row near the bottom. | general.numbers | `showMetrics`, true | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`today`) | - |
| Dashboard | Today's cards (focused, off task, distracted, longest, jumps, window switches, done, left in queue), timeline, every task with its places, and the jump log. Opening the app again shows it. | - | - | [DashboardView.swift](../Sources/Sidetrack/DashboardView.swift), [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift) (`applicationShouldHandleReopen`) | - |
| Dashboard task editing | Rename, park, done, resume, reopen; add or remove whole-app rules and places. | - | - | [DashboardView.swift](../Sources/Sidetrack/DashboardView.swift) (`TaskRow`) | - |
| New day | At the first tick of a day, splits the open session at midnight and marks unfinished tasks carried over. | tracking.history | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`rollDayIfNeeded`) | - |
| Keep history | Finished tasks, jumps and time older than this are cleared at the start of a day. | tracking.history | `historyDays`, 30 days | [Store.swift](../Sources/Sidetrack/Store.swift) (`rollDayIfNeeded`) | - |

## Menu bar and Dock

See [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift), [DockTile.swift](../Sources/Sidetrack/DockTile.swift) and [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Menu bar item | An AppKit status item: scope icon, pause icon while away, moon while asleep; the task name in the tooltip. | general.overview | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`refreshIcon`) | - |
| First-run position | Asks for a spot near the right end so it does not land under the app menus on a notched Mac; launch logs where it landed. | - | `NSStatusItem Preferred Position SidetrackItem`, 260 | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`init`) | - |
| Task name in the menu bar | The task's name beside the icon, cut to a length. | general.menubar-task | `menuBarTask`, false; `menuBarTaskChars`, 16 | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`refreshIcon`) | - |
| Time in the menu bar | Today's time on the task beside the icon. | general.menubar-time | `menuBarTime`, true | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`refreshIcon`) | - |
| Jumped-from count | "+2" beside the icon; with no task the count shows on its own. | general.menubar-jumped | `menuBarJumped`, false | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`refreshIcon`) | - |
| Footer | AI status dot, the shortcut's keys, the moon, Feedback, Settings and Quit. | - | - | [MenuView.swift](../Sources/Sidetrack/MenuView.swift) (`footer`, `FooterButton`) | - |
| Live Dock icon | Today's time on the task along the bottom and a badge for how many you jumped from; redraws every 30 s. | general.dock | `showInDock`, true | [DockTile.swift](../Sources/Sidetrack/DockTile.swift) | - |
| Dock menu | Right-click: the task and its time, Done, each task to go back to, Sleep or Wake up, Dashboard, Settings. | general.dock | - | [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift) (`applicationDockMenu`) | - |
| App icon | White pencil drawing a circle (`pencil.and.outline`) on a lilac to violet square, drawn by a script. | - | - | [scripts/make-icon.swift](../scripts/make-icon.swift) | - |

## Settings and Help

See [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) and [Help.swift](../Sources/Sidetrack/Help.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Settings window | Sidebar with one page per Help category (General, Check-ins, Distracted, Voice, To-do list, AI, Tracking, Ignored apps) and Help. | - | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) | - |
| Open Settings on a page | Other parts of the app open Settings straight on a page (the 🌀 right-click opens Distracted). | - | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`SettingsRouter`), [Support.swift](../Sources/Sidetrack/Support.swift) (`Windows.showSettings`) | - |
| Help catalog | Every explanation as data; Settings shows each under its control (`HelpText`, `Intro`), `HelpTip` puts one behind an ⓘ. | - | - | [Help.swift](../Sources/Sidetrack/Help.swift) | - |
| Help page | Lists and searches every entry by category. | - | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`HelpPage`), [Help.swift](../Sources/Sidetrack/Help.swift) (`search`) | - |
| Open at login | Registers Sidetrack as a login item. | general.login | - (system login item, `SMAppService`) | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) (`setOpenAtLogin`) | - |
| Onboarding | First run: a centered window, seven animated pages under the tagline "Always finish what you started.": attention hopping across apps and back; the panel as a stack (a new task pushes the last one to Up next, finishing pops it and the next rises, until everything is done) beside the morning that caused it; three things to know (start it by typing, saying or AI; get sidetracked; come back and finish); windows sorting themselves into the task they belong to; permissions with live checkmarks; the shortcut; ready. Ends with "Take the tutorial" or Skip. The page survives a relaunch; closing the window counts as done. | general.onboarding, onboarding.* | `onboarded`, false; `onboardingPage` | [Onboarding.swift](../Sources/Sidetrack/Onboarding.swift), [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift) | - |
| Tutorial | A card beside the real panel walks you through using it, one click at a time, 13 steps: the panel; start a detour (a checkout bug) from the bar; go back from Up next; still on it (this window joins the task); Ignore; Up next as a queue (drag, check off a row); Later; adding from the to-do list; the "Back to" countdown; the 🌀; finishing; free vs AI. Steps move on when the click lands; "Do it for me" answers through the panel the same way. | general.tutorial, tutorial.* | - | [Tutorial.swift](../Sources/Sidetrack/Tutorial.swift) | - |
| Practice data | While the tutorial runs, the panel shows sample tasks (`Tutorial.sample()`); your own are set aside with their clock stopped, nothing is saved, and they come back exactly as they were. The to-do drawer and Later show on sample to-dos (`Todoist.sample`, `Tutorial.todos`) whether Todoist is connected or not, and nothing is sent to Todoist meanwhile. A quit mid-tutorial leaves the file as it was. | general.tutorial | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`beginPractice`, `endPractice`) | - |
| Show onboarding / Take the tutorial | Settings, General, Getting started: opens either again. | general.onboarding, general.tutorial | - | [SettingsView.swift](../Sources/Sidetrack/SettingsView.swift) | - |
| Plan gate | `Feature` lists what could be paid with the lowest `Plan` that has it; `featureAvailable()` is the only check. AI reads are Pro; your own OpenRouter key counts as Pro until billing exists. "Not now" on the tutorial's AI step is saved for a later offer. | tutorial.ai | `introDeclinedAIAt`, unset | [Plan.swift](../Sources/Sidetrack/Plan.swift), [AIClient.swift](../Sources/Sidetrack/AIClient.swift) (`isReady`) | - |

## Feedback

See [Feedback.swift](../Sources/Sidetrack/Feedback.swift) and [server/api/feedback.js](../server/api/feedback.js).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| Feedback box | The footer's bubble opens a box in the panel; Return sends it. | - | - | [Feedback.swift](../Sources/Sidetrack/Feedback.swift) (`FeedbackView`) | - |
| Optional feedback endpoint | A configured `POST /api/feedback` endpoint may file an issue with the operator's preferred project and label; the Linear key lives only on the server. | - | - | [Feedback.swift](../Sources/Sidetrack/Feedback.swift) (`send`), [server/api/feedback.js](../server/api/feedback.js) | - |
| Report contents | Message, app version, macOS version and AI status; the debug log only when switched on. | general.data | - | [Feedback.swift](../Sources/Sidetrack/Feedback.swift) (`report`), [Support.swift](../Sources/Sidetrack/Support.swift) (`Log.tail`) | - |
| GitHub issue draft | By default, or when the optional endpoint fails, a prefilled public issue draft opens for review, without the log. | - | - | [Feedback.swift](../Sources/Sidetrack/Feedback.swift) (`openIssue`) | - |
| Keys stay in the box | While the box has the keyboard, keys are not answers and esc is not grabbed. | - | - | [Feedback.swift](../Sources/Sidetrack/Feedback.swift), [CheckIn.swift](../Sources/Sidetrack/CheckIn.swift) (`keysElsewhere`) | - |

## Data and privacy

See [Store.swift](../Sources/Sidetrack/Store.swift) and [Support.swift](../Sources/Sidetrack/Support.swift).

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| One state file | Everything in `~/Library/Application Support/Sidetrack/state.json`; Settings has Show data folder and Open dashboard. | general.data | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`save`, `load`), [Models.swift](../Sources/Sidetrack/Models.swift) (`Snapshot`, `Paths`) | - |
| Older files still load | New fields are optional so older state files decode. | - | - | [Models.swift](../Sources/Sidetrack/Models.swift) | - |
| Unreadable state backup | A state file that fails to decode is moved aside as `state-unreadable-<time>.json`. | - | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`load`) | - |
| Clean and unclean quit | Quit closes the session and resumes the task on next launch; after a crash the open session ends at the file's last write. | - | - | [Store.swift](../Sources/Sidetrack/Store.swift) (`quit`, `load`) | - |
| Secrets in the Keychain | Keys and tokens live in the login Keychain under `com.theopenstudio.sidetrack`, never in files. | ai.provider, todo.token | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`Keychain`) | - |
| Local debug log | `sidetrack.log` beside the state file, with window titles; never leaves the Mac unless attached to feedback; removed past 2 MB at launch. | general.data | - | [Support.swift](../Sources/Sidetrack/Support.swift) (`Log`) | - |

## Debug hooks

`notifyutil -p <name>` from a terminal. Files land in the data folder.

| Feature | What it does (one line) | Help id | Setting (Prefs key, default) | Code | Issue |
|---|---|---|---|---|---|
| `com.theopenstudio.sidetrack.snapshot` | Opens the panel without taking the keyboard, saves `panel.png` and `dock.png`, closes what it opened. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) (`snapshot`) | - |
| `…snapshot.menu` | The same, saved to `menu.png`. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |
| `…snapshot.settings` | Opens Settings (comes forward), saves `settings.png`, closes it again unless it was open. | - | `snapshotSettingsPage`, unset (a category, like "distracted") | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |
| `…snapshot.sidetrack` | Pops up "You seem distracted" as if the AI saw a feed, saves `panel.png`, closes before anything is marked. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |
| `…snapshot.back` | Pops up "Back to" the top task on Up next, saves `panel.png`, closes before it switches. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |
| `…snapshot.guess` (in progress) | A check-in whose AI read something new, so the bar offers its guess; saves `panel.png` and closes. | - | - | [StatusBar.swift](../Sources/Sidetrack/StatusBar.swift) | - |
| `…probe.page` | Logs the page each running Electron app shows and what Sidetrack would use; asks for Accessibility first. | - | - | [PageInfo.swift](../Sources/Sidetrack/PageInfo.swift) (`probe`) | - |
| `scripts/back-stats.sh [days]` | Reads the log and counts "Back to" countdowns: switched, stayed (esc, a wrong guess), moved on, and missed (a task picked by hand that could have switched on its own). | - | - | [back-stats.sh](../scripts/back-stats.sh) | - |
| `…snapshot.onboarding` / `…snapshot.tutorial` / `…snapshot.onboarding.here` | Opens onboarding or the tutorial, or moves it a step on (`.here` captures the page as it is, to catch an animation partway) (the tutorial does the step for you), and saves `onboarding.png` (just that window, even when covered) or `tutorial.png` (the card and the panel). Past the last step it closes. | - | - | [Onboarding.swift](../Sources/Sidetrack/Onboarding.swift), [Tutorial.swift](../Sources/Sidetrack/Tutorial.swift) (`snapshotStep`) | - |
| `…hotkey.down` / `…hotkey.up` | Press and release the shortcut without a keyboard; hold them apart to test talking. | - | - | [SidetrackApp.swift](../Sources/Sidetrack/SidetrackApp.swift) | - |
