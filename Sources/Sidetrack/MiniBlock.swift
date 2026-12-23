import SwiftUI

/// Sidetrack's own countdowns, as a small live block under the menu bar icon instead of the full panel: "You seem
/// distracted" (red), "Back to" a task (green), and "Now on" the task that just took over (blue: after Done, another
/// task clicked, something new started). The first two run down and then it happens; "Now on" has already happened and
/// runs down to going away. The check does it now (or says got it), ✕ does what esc does, and a click anywhere else on
/// it stops the bar and opens the full panel. `StatusBar` owns its window; the countdown is `CheckInController.pending` (`showsMini`).
struct MiniBlock: View {
    @ObservedObject var controller: CheckInController

    static let width: CGFloat = 340
    static let cornerRadius: CGFloat = 18

    var body: some View {
        VStack(spacing: 0) {
            if let p = controller.pending, p.auto, let item = controller.item {
                content(Mode(p, item), p)
            }
        }
        .frame(width: Self.width)
        .tipLayer()
        .background {
            if #unavailable(macOS 26) { VisualEffect() }
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .overlay {
            if #unavailable(macOS 26) {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous).strokeBorder(Color.primary.opacity(0.12))
            }
        }
    }

    private func content(_ m: Mode, _ p: PendingAnswer) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: m.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(m.tint)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.label).fontWeight(.semibold).lineLimit(1)
                    Text(m.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                RoundButton(icon: "checkmark", tint: m.tint, size: 26, filled: true, help: m.now) { controller.lockIn() }
                RoundButton(icon: "xmark", size: 26, help: m.stop) { controller.escape() }
            }
            RunDown(pending: p, tint: m.tint, text: m.running)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .onTapGesture { controller.expand() }
        .tip("Click to answer yourself")
    }

    /// The words and color for each kind of countdown.
    private struct Mode {
        let tint: Color
        let icon: String
        let detail: String
        /// The check's tip.
        let now: String
        /// The ✕'s tip.
        let stop: String
        /// The line over the bar, given the seconds left.
        let running: (Int) -> String

        @MainActor init(_ p: PendingAnswer, _ item: CheckIn) {
            let current = item.current?.name
            if p.notice {
                let waiting = Store.shared.parked.count
                tint = Tint.blue
                icon = "scope"
                detail = item.nowOn?.note ?? (waiting > 0 ? "\(waiting) on Up next" : "Nothing else on Up next")
                now = "Got it"
                stop = "Dismiss (esc)"
                running = { "Closing in \($0)s · esc to dismiss" }
            } else if p.isBack {
                let stay = current.map { "esc to stay on \($0)" } ?? "esc to leave it"
                tint = Tint.green
                icon = "arrow.uturn.backward"
                detail = "Counts from when you got here" + (current.map { " · \($0) goes on Up next" } ?? "")
                now = "Switch now"
                stop = "Not that: \(stay)"
                running = { "Switching in \($0)s · \(stay)" }
            } else {
                tint = Tint.red
                icon = "arrow.triangle.branch"
                detail = "The time since you left \(current ?? "your task") comes off it"
                now = "Mark it now"
                stop = "I'm not distracted: carry on (esc)"
                running = { "Marking distracted in \($0)s · esc to carry on" }
            }
        }
    }
}

/// The bar that runs down to a countdown's deadline, with what happens then written over it.
struct RunDown: View {
    let pending: PendingAnswer
    let tint: Color
    let text: (Int) -> String

    var body: some View {
        TimelineView(.animation) { context in
            let total = max(pending.total, 0.1)
            let remaining = max(0, pending.deadline.timeIntervalSince(context.date))
            VStack(alignment: .leading, spacing: 5) {
                Text(text(Int(remaining.rounded(.up))))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                GeometryReader { geo in
                    Capsule().fill(Color.primary.opacity(0.08))
                        .overlay(alignment: .leading) {
                            Capsule().fill(tint.gradient).frame(width: geo.size.width * remaining / total)
                        }
                }
                .frame(height: 4)
            }
        }
    }
}
