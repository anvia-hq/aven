import SwiftUI

/// A thin horizontal meter for one fraction (context window, usage limit, host CPU).
struct MeterBar: View {
    /// 0...1
    let value: Double
    var tint: Color = Color.aven.foreground
    var height: CGFloat = 4

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.aven.control)
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, proxy.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        // The fill grows; with Reduce Motion it jumps to the new value.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: value)
        .accessibilityHidden(true)
    }
}

/// Several fractions side by side in one bar, e.g. token usage by kind.
struct StackedUsageBar: View {
    struct Segment: Identifiable {
        let id: String
        let value: Double
        let color: Color
    }

    let segments: [Segment]
    var height: CGFloat = 6

    var body: some View {
        let total = max(segments.map(\.value).reduce(0, +), 1)
        GeometryReader { proxy in
            let gaps = CGFloat(max(segments.count - 1, 0)) * 2
            HStack(spacing: 2) {
                ForEach(segments) { segment in
                    Capsule()
                        .fill(segment.color)
                        .frame(width: max(height, (proxy.size.width - gaps) * segment.value / total))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A tiny labelled vertical meter, as in the desktop host rows ("CPU 12%").
struct MiniMeter: View {
    let label: String
    let value: Double

    // Tiny by design, but they grow with the person's text size.
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 7
    @ScaledMetric(relativeTo: .caption2) private var valueSize: CGFloat = 8
    @ScaledMetric(relativeTo: .caption2) private var barHeight: CGFloat = 12

    var body: some View {
        HStack(spacing: 3) {
            ZStack(alignment: .bottom) {
                Capsule().fill(Color.aven.control)
                Capsule()
                    .fill(tint)
                    .frame(height: barHeight * min(max(value, 0.08), 1))
            }
            .frame(width: 3, height: barHeight)
            VStack(alignment: .leading, spacing: 0) {
                Text(label)
                    .font(.system(size: labelSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.aven.mutedForeground)
                Text("\(Int((value * 100).rounded()))%")
                    .font(.system(size: valueSize, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color.aven.foregroundSoft)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(Int((value * 100).rounded())) percent")
    }

    private var tint: Color {
        switch value {
        case ..<0.6: Color.aven.running
        case ..<0.85: Color.aven.needsYou
        default: Color.aven.failed
        }
    }
}

#if DEBUG
#Preview("Meters") {
    VStack(spacing: 16) {
        MeterBar(value: 0.05)
        MeterBar(value: 0.78)
        MeterBar(value: 0.92, tint: Color.aven.failed)
        StackedUsageBar(segments: [
            .init(id: "in", value: 165, color: Color.aven.usageInput),
            .init(id: "out", value: 5, color: Color.aven.usageOutput),
            .init(id: "cr", value: 118, color: Color.aven.usageCacheRead),
        ])
        HStack {
            MiniMeter(label: "CPU", value: 0.12)
            MiniMeter(label: "MEM", value: 0.21)
            MiniMeter(label: "DSK", value: 0.9)
        }
    }
    .previewCard()
}
#endif
