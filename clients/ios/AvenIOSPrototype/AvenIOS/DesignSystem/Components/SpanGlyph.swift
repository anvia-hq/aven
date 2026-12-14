import SwiftUI

/// The small symbol that marks one step of a run (tool call, generation, question).
struct SpanGlyph: View {
    let kind: AgentStep.Kind
    var isLive = false

    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 14

    var body: some View {
        Image(systemName: kind.symbolName)
            .font(.system(size: size * 0.85, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var tint: Color {
        if kind == .question { return Color.aven.needsYou }
        return isLive ? Color.aven.running : Color.aven.mutedForeground
    }
}

extension AgentStep.Kind {
    var symbolName: String {
        switch self {
        case .generation: "sparkles"
        case .tool: "terminal"
        case .question: "questionmark.bubble"
        }
    }
}

#if DEBUG
#Preview("Span glyphs") {
    HStack(spacing: 12) {
        SpanGlyph(kind: .generation)
        SpanGlyph(kind: .tool, isLive: true)
        SpanGlyph(kind: .question)
    }
    .previewCard()
}
#endif
