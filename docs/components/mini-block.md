# Mini block

The small glass block that hangs under the menu bar icon while Sidetrack counts down to doing something on its own. Code name `MiniBlock` ([MiniBlock.swift](../../Sources/Sidetrack/MiniBlock.swift)); `StatusBar` owns its window. This is the reference for onboarding scenes and demos.

## What it is for

Some answers Sidetrack is sure enough to give itself: you look distracted, or you went back to a task. And whenever a task takes over as the current one, it says which. It doesn't open the whole panel for those. It shows a live notification: what is about to happen (or just did), a bar running down, and a way to stop it. If you do nothing, it happens. The full panel is one click away when you'd rather choose yourself.

## Anatomy

Left to right, then the bar under it:

1. **Mark.** The mode's icon in its color.
2. **Title.** What will happen: "You seem distracted", "Back to *task*", "Now on *task*".
3. **Detail.** One line under the title: what it means for your time, or the task's note (or how many are on Up next).
4. **Check** (filled, mode color). Does it now.
5. **✕** (gray). What esc does.
6. **Run-down line and bar.** "Marking distracted in 4s · esc to carry on" over a bar that empties to the deadline (`RunDown`, shared with the voice card in the panel).

Size: 340pt wide, 18pt corners, Liquid Glass on macOS 26 (the menu material before). Centered under the icon, top edge 6pt below the menu bar.

## Modes

| Mode | Color | When | When the bar runs out | ✕ / esc |
|---|---|---|---|---|
| You seem distracted | red | The AI or the Distracted list says distracting while you're on a task | Marks Distracted since you left the task | Carry on; that window is left alone a while |
| Back to | green | You settled in a window of something on Up next, sure enough | Switches to it, counted from when you got there | Stay on your task; that window is left alone a while |
| Now on | blue | A task took over as current: Done and the next one comes up (circle, "done", Dock menu, dashboard), another task clicked in Up next (panel, Dock menu, dashboard), or something new started | Nothing: the switch already happened; the block goes away | Dismiss. The check says got it |

## States

| State | What shows |
|---|---|
| Counting down | The block alone. The panel and the bar under it stay shut. Esc works from any app. |
| Clicked | The countdown stops, the block goes, the full panel opens with the same question and the keyboard. |
| Check clicked | It happens now and the block goes. |
| Switched windows | Distracted and Back to close and nothing happens. Now on stays (the switch usually brings the task's app forward). |
| Seconds at 0 | No block: Distracted only says it looks distracting, Back to asks, and a task taking over just takes over. |

## How to show each one

```bash
notifyutil -p com.theopenstudio.sidetrack.snapshot.sidetrack   # You seem distracted
notifyutil -p com.theopenstudio.sidetrack.snapshot.back        # Back to the top task on Up next
notifyutil -p com.theopenstudio.sidetrack.snapshot.now         # Now on, as after Done or clicking another task
```

Each saves `panel.png` to the data folder and closes before the countdown ends, so nothing is marked, switched or finished. Back to and Now on need something on Up next.
