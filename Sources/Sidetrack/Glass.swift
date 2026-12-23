import SwiftUI

/// The look shared by the panel: Liquid Glass behind everything (macOS 26, see `StatusBar`),
/// soft translucent fills on top of it, round tinted buttons, and capsule inputs.
enum Tint {
    // Fixed colors: the system accent is grey under Graphite and reads as disabled.
    static let blue = Color(red: 0.16, green: 0.45, blue: 0.95)
    static let green = Color(red: 0.19, green: 0.74, blue: 0.39)
    static let orange = Color(red: 1.0, green: 0.62, blue: 0.04)
    static let red = Color(red: 1.0, green: 0.27, blue: 0.23)
    static let purple = Color(red: 0.62, green: 0.38, blue: 0.95)
    static let indigo = Color(red: 0.36, green: 0.36, blue: 0.9)
    static let gray = Color.gray
}

/// A translucent fill with a light top edge, for rows and cards sitting on the glass.
struct Pane<S: InsettableShape>: View {
    let shape: S
    var tint: Color? = nil

    var body: some View {
        shape
            .fill(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(Color.primary.opacity(0.07)))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(tint == nil ? 0.22 : 0.35), .white.opacity(0.04)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75))
    }
}

/// A circular icon button, Control Center style, with an optional caption underneath.
struct RoundButton: View {
    let icon: String
    var label: String? = nil
    var tint: Color = Tint.gray
    var size: CGFloat = 34
    /// Filled with the tint (the main action) or a soft tinted wash.
    var filled = false
    var help: String? = nil
    /// The pointer is over it (the caller tracks that): a stronger wash and a slightly bigger circle.
    var highlighted = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(filled ? Color.white : tint)
                    .frame(width: size, height: size)
                    .background(Pane(shape: Circle(), tint: filled ? tint : nil))
                    .background(Circle().fill(filled ? Color.clear : tint.opacity(highlighted ? 0.3 : 0.14)))
                    .scaleEffect(highlighted ? 1.08 : 1)
                if let label {
                    Text(label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .focusEffectDisabled()
        .tip(help)
    }
}

/// Shrinks a little while pressed.
struct Pressable: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.spring(response: 0.2, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// A capsule around a plain text field and the round buttons tucked inside it on the right, like a message bar.
struct Bubble<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 6) { content() }
            .textFieldStyle(.plain)
            .padding(.leading, 14)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .frame(minHeight: 36)
            .background(Pane(shape: Capsule()))
    }
}

// MARK: Tooltips

/// Hover tooltips drawn inside the panel. AppKit tooltips only show in the active app, and the panel
/// almost never belongs to the active app, so `.help` stays silent there.
struct Tip {
    let text: String
    let anchor: Anchor<CGRect>
}

struct TipKey: PreferenceKey {
    static let defaultValue: Tip? = nil
    static func reduce(value: inout Tip?, nextValue: () -> Tip?) { value = value ?? nextValue() }
}

/// Shows `text` after a short hover. The panel root draws it (`tipLayer`) so it can sit above everything.
struct Tipped: ViewModifier {
    let text: String?
    @State private var showing = false
    @State private var wait: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onHover { inside in
                wait?.cancel()
                guard inside else { showing = false; return }
                wait = Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    if !Task.isCancelled { showing = true }
                }
            }
            .onDisappear { wait?.cancel(); showing = false }
            .anchorPreference(key: TipKey.self, value: .bounds) { anchor in
                guard showing, let text, !text.isEmpty else { return nil }
                return Tip(text: text, anchor: anchor)
            }
    }
}

extension View {
    func tip(_ text: String?) -> some View { modifier(Tipped(text: text)) }

    /// Draws the hovered tooltip, kept inside this view's bounds.
    func tipLayer() -> some View {
        overlayPreferenceValue(TipKey.self) { tip in
            GeometryReader { proxy in
                if let tip {
                    TipPlacement(target: proxy[tip.anchor]) {
                        Text(tip.text)
                            .font(.caption)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(.regularMaterial))
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
        }
    }
}

/// Puts the tooltip just above its target (below it near the top edge), clamped inside the bounds.
struct TipPlacement: Layout {
    let target: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let tip = subviews.first else { return }
        let size = tip.sizeThatFits(ProposedViewSize(width: min(260, bounds.width - 16), height: nil))
        let x = min(max(target.midX - size.width / 2, 8), bounds.width - 8 - size.width)
        var y = target.minY - size.height - 6
        if y < 6 { y = target.maxY + 6 }
        tip.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: ProposedViewSize(size))
    }
}
