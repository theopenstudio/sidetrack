import SwiftUI

/// What the mic is hearing, as a short history of loudness, newest last. Its own object so the 40 updates a
/// second redraw only the waveform, not the whole panel.
@MainActor
final class VoiceMeter: ObservableObject {
    static let shared = VoiceMeter()
    static let count = 28

    @Published private(set) var bars = [Float](repeating: 0, count: VoiceMeter.count)
    private var smooth: Float = 0
    /// Loudest recent level, so a quiet mic and a loud one both fill the height.
    private var peak: Float = 0.3
    private var tick = 0

    func reset() {
        bars = [Float](repeating: 0, count: Self.count)
        smooth = 0
        peak = 0.3
        tick = 0
    }

    /// `rms` is the raw signal strength of one slice of audio (about 20 ms).
    func push(_ rms: Float) {
        // Decibels, since loudness is heard that way: -55 dB is the room, -15 dB is a raised voice.
        let db = 20 * log10(max(rms, 1e-5))
        let level = min(max((db + 55) / 40, 0), 1)
        // Quick to rise on a syllable, slower to fall, so it breathes with the voice instead of flickering.
        smooth += (level - smooth) * (level > smooth ? 0.65 : 0.22)
        peak = max(smooth, peak * 0.996, 0.3)
        // Two slices to a bar: about 20 bars a second, a pace the eye can follow.
        tick += 1
        guard tick % 2 == 0 else { return }
        let shaped = pow(min(smooth / peak, 1), 1.15)
        bars.removeFirst()
        bars.append(shaped)
    }
}

/// A scrolling waveform of the voice: mirrored bars around the middle line, older ones fading out.
struct Waveform: View {
    @ObservedObject private var meter = VoiceMeter.shared
    var tint: Color = Tint.red

    var body: some View {
        Canvas { context, size in
            let bars = meter.bars
            let gap: CGFloat = 2
            let width = (size.width - gap * CGFloat(bars.count - 1)) / CGFloat(bars.count)
            let mid = size.height / 2
            for (i, value) in bars.enumerated() {
                let age = CGFloat(i) / CGFloat(bars.count - 1)
                let height = max(3, CGFloat(value) * size.height)
                let rect = CGRect(x: CGFloat(i) * (width + gap), y: mid - height / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                             with: .color(tint.opacity(0.25 + 0.75 * age)))
            }
        }
        .frame(height: 28)
        .accessibilityLabel("Listening")
    }
}
