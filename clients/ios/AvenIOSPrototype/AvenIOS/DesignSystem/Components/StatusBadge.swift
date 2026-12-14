import SwiftUI

/// Status pill: tinted fill, symbol and label. Never colour alone.
struct StatusBadge: View {
    let status: SessionStatus

    var body: some View {
        Label(status.label, systemImage: status.symbolName)
            .labelStyle(BadgeLabelStyle())
            .font(Font.aven.pill)
            .foregroundStyle(status.tint)
            .padding(.horizontal, AvenSpacing.xs)
            .padding(.vertical, 3)
            .background(status.fill, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AvenSpacing.chipRadius, style: .continuous)
                    .strokeBorder(status.line, lineWidth: 1)
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Status: \(status.label)")
    }
}

private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

#if DEBUG
#Preview("All statuses") {
    VStack(alignment: .leading, spacing: 12) {
        ForEach(SessionStatus.allCases, id: \.self) { status in
            StatusBadge(status: status)
        }
    }
    .previewCard()
}

#Preview("Statuses, largest text") {
    VStack(alignment: .leading, spacing: 12) {
        ForEach(SessionStatus.allCases, id: \.self) { status in
            StatusBadge(status: status)
        }
    }
    .previewCard()
    .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
