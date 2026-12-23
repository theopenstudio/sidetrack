import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: Store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                cards
                TimelineBar(store: store)
                tasks
                jumpLog
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 720, minHeight: 560)
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Today").font(.largeTitle.weight(.bold))
                Text(store.now.formatted(date: .complete, time: .omitted)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { Windows.showSettings() } label: { Label("Settings", systemImage: "gearshape") }
        }
    }

    private var cards: some View {
        let left = store.parked.count + (store.current == nil ? 0 : 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            Card(title: "Focused", value: store.focusToday.hm, caption: "in a task's windows, or ones you said were part of it")
            Card(title: "Off task", value: store.offTaskToday.hm, caption: "at the Mac, not on a task")
            Card(title: "Distracted", value: store.distractedToday.hm, caption: "marked with the 🌀 or when \"You seem distracted\" ran out")
            Card(title: "Longest stretch", value: store.longestToday.hm, caption: "one task, gaps under 2 min don't break it")
            Card(title: "Task jumps", value: "\(store.jumpsToday)", caption: "left unfinished work for something else")
            Card(title: "Window switches", value: "\(store.switchesToday)", caption: "every app, window or tab change")
            Card(title: "Done", value: "\(store.doneToday.count)", caption: "finished today")
            Card(title: "Left in queue", value: "\(left)", caption: left == 0 ? "clear" : "goal: zero by tonight")
        }
    }

    @ViewBuilder private var tasks: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let current = store.current {
                GroupTitle("Now")
                TaskRow(task: current, store: store)
            }
            GroupTitle("Jumped from (\(store.parked.count))")
            if store.parked.isEmpty {
                Text("Nothing parked.").foregroundStyle(.secondary)
            }
            ForEach(store.parked) { TaskRow(task: $0, store: store) }
            if !store.doneToday.isEmpty {
                GroupTitle("Done today (\(store.doneToday.count))")
                ForEach(store.doneToday) { TaskRow(task: $0, store: store) }
            }
        }
    }

    private var jumpLog: some View {
        VStack(alignment: .leading, spacing: 6) {
            GroupTitle("What happened")
            let jumps = Array(store.todayJumps.reversed())
            if jumps.isEmpty { Text("No switches yet today.").foregroundStyle(.secondary) }
            ForEach(Array(jumps.enumerated()), id: \.offset) { _, jump in
                HStack(alignment: .firstTextBaseline) {
                    Text(jump.at, style: .time)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .leading)
                    Text(store.describe(jump))
                    if jump.isJump {
                        Text("jump").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                    }
                }
                .font(.callout)
            }
        }
    }
}

struct TimelineBar: View {
    @ObservedObject var store: Store

    var body: some View {
        let sessions = store.todaySessions
        let start = sessions.map(\.start).min() ?? store.now
        let end = store.now
        let span = max(end.timeIntervalSince(start), 60)
        let totals = Dictionary(grouping: sessions, by: \.taskID)
            .mapValues { $0.reduce(0) { $0 + ($1.end ?? end).timeIntervalSince($1.start) } }
            .sorted { $0.value > $1.value }

        VStack(alignment: .leading, spacing: 8) {
            GroupTitle("Timeline")
            if sessions.isEmpty {
                Text("No tracked time yet today.").foregroundStyle(.secondary)
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06))
                        ForEach(Array(sessions.enumerated()), id: \.offset) { _, s in
                            RoundedRectangle(cornerRadius: 3)
                                .fill(TaskColor.of(s.taskID))
                                .frame(width: max((s.end ?? end).timeIntervalSince(s.start) / span * geo.size.width, 2), height: 30)
                                .offset(x: s.start.timeIntervalSince(start) / span * geo.size.width)
                                .help(store.task(s.taskID)?.name ?? "")
                        }
                    }
                }
                .frame(height: 30)
                HStack {
                    Text(start, style: .time)
                    Spacer()
                    Text(end, style: .time)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(totals, id: \.key) { id, time in
                        HStack(spacing: 6) {
                            Circle().fill(TaskColor.of(id)).frame(width: 8, height: 8)
                            Text(store.task(id)?.name ?? "Deleted").lineLimit(1)
                            Text(time.hm).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .font(.callout)
                    }
                }
            }
        }
    }
}

struct TaskRow: View {
    let task: FocusTask
    @ObservedObject var store: Store
    @State private var expanded = false
    @State private var name = ""

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            details
        } label: {
            HStack(spacing: 8) {
                Circle().fill(TaskColor.of(task.id)).frame(width: 8, height: 8)
                TextField("Task", text: $name)
                    .textFieldStyle(.plain)
                    .font(.body.weight(.medium))
                    .onSubmit { store.rename(task.id, name) }
                if task.carriedOver {
                    Text("carried over").font(.caption2.weight(.semibold)).foregroundStyle(.orange)
                }
                Spacer()
                Text(store.timeToday(task.id).hm).monospacedDigit().foregroundStyle(.secondary)
                actions
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.04)))
        .onAppear { name = task.name }
        .onChange(of: task.name) { name = task.name }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 6) {
            switch task.status {
            case .active:
                Button("Park") { store.park() }
                Button("Done") { CheckInController.shared.finishCurrent() }
            case .parked:
                Button("Resume") { CheckInController.shared.swap { store.resume(task.id, bringForward: true) } }
                Button("Done") { store.complete(task.id) }
            case .done, .dropped:
                Button("Reopen") { store.reopen(task.id) }
            }
        }
        .controlSize(.small)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let note = task.note {
                Text("Left off: \(note)").font(.callout)
            }
            if !task.wholeApps.isEmpty {
                Text("Any window or page counts in:").font(.caption).foregroundStyle(.secondary)
                ForEach(task.wholeApps, id: \.self) { bundleID in
                    HStack {
                        AppIcon(bundleID: bundleID).frame(width: 16, height: 16)
                        Text(Place.siteName(bundleID) ?? task.places.first { $0.bundleID == bundleID }?.appName ?? bundleID).font(.callout)
                        Spacer()
                        Button("Remove") { store.setWholeApp(bundleID, false, for: task.id) }
                    }
                }
            }
            Text("Places (\(task.places.count))").font(.caption).foregroundStyle(.secondary)
            if task.places.isEmpty {
                Text("None yet. Places get added when you confirm a check-in.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(task.places.reversed(), id: \.key) { p in
                HStack {
                    AppIcon(bundleID: p.bundleID).frame(width: 16, height: 16)
                    Text(p.label).lineLimit(1).font(.callout)
                    Spacer()
                    Button(Place.siteName(p.scope) != nil ? "Whole site" : "Whole app") { store.setWholeApp(p.scope, true, for: task.id) }
                        .disabled(p.isIn(task.wholeApps))
                    Button { store.removePlace(p.key, from: task.id) } label: { Image(systemName: "minus.circle") }
                        .help("Forget this place")
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(.leading, 18)
        .padding(.top, 6)
    }
}

struct Card: View {
    let title: String
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.title.weight(.semibold)).monospacedDigit()
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }
}

struct GroupTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.headline) }
}
