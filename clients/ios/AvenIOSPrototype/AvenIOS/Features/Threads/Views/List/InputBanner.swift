import SwiftUI

/// A thread waiting on the person (question or secret). Sits above the run board; the whole
/// banner opens the thread.
struct InputBanner: View {
    let session: SessionSummary
    var readOnlyReason: ThreadReadOnlyReason? = nil
    let onAnswer: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var question: String {
        session.pendingQuestion ?? SessionEventReducer.question(from: session.lastEventSummary)
    }

    private var actionTitle: String {
        if readOnlyReason != nil { return "View" }
        if session.pendingKind == .secret { return session.isCreatedByViewer ? "Add" : "View" }
        return "Answer"
    }

    var body: some View {
        Button(action: onAnswer) {
            let layout =
                dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.sm))
                : AnyLayout(HStackLayout(alignment: .center, spacing: AvenSpacing.sm))

            layout {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: session.pendingKind.symbolName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.aven.needsYou)
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(readOnlyReason == .offline ? "Last known: " : "")\(session.pendingKind.verb) · \(session.title)")
                            .font(Font.aven.pill)
                            .foregroundStyle(Color.aven.needsYou)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        Text(question)
                            .font(Font.aven.body)
                            .foregroundStyle(Color.aven.foreground)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                            .multilineTextAlignment(.leading)
                        ThreadRowMeta(session: session, tone: Color.aven.mutedOnTint)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Only the creator can provide a secret; anyone else can only look.
                Text(actionTitle)
                    .font(Font.aven.button)
                    .foregroundStyle(readOnlyReason == nil ? Color.aven.onNeedsYou : Color.aven.foreground)
                    .padding(.horizontal, AvenSpacing.sm)
                    .padding(.vertical, 7)
                    .background(
                        readOnlyReason == nil ? Color.aven.needsYou : Color.aven.control,
                        in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 2, style: .continuous)
                    )
                    .fixedSize()
            }
            .padding(AvenSpacing.sm)
            .background(
                Color.aven.needsYouFill,
                in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                    .strokeBorder(Color.aven.needsYouLine, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ThreadSpokenSummary.description(for: session, now: .now, isStale: readOnlyReason == .offline))
        .accessibilityValue(readOnlyReason == nil ? "" : "Read only")
        .accessibilityHint(readOnlyReason?.message ?? (actionTitle == "View" ? "Opens the thread" : "Opens the thread to answer"))
        .accessibilityAddTraits(.isButton)
    }
}

#if DEBUG
#Preview("Waiting banners") {
    VStack(spacing: 10) {
        InputBanner(session: PreviewData.waitingOnQuestion) {}
        InputBanner(session: PreviewData.waitingOnSecret) {}
    }
    .previewCard()
}

#Preview("Waiting banners, largest text") {
    VStack(spacing: 10) {
        InputBanner(session: PreviewData.waitingOnQuestion) {}
        InputBanner(session: PreviewData.waitingOnSecret) {}
    }
    .previewCard()
    .environment(\.dynamicTypeSize, .accessibility2)
}
#endif
