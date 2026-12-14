import SwiftUI

struct NextRunModelButton: View {
    let selection: ThreadModelSelection?
    let action: () -> Void

    var body: some View {
        let value = ThreadOverview.modelText(model: selection?.model.name, effort: selection?.resolvedEffort) ?? "Server default"
        Button(action: action) {
            HStack(spacing: AvenSpacing.xs) {
                VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                    Text("Next run").foregroundStyle(Color.aven.mutedForeground)
                    Text(value)
                        .foregroundStyle(Color.aven.foregroundSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: AvenSpacing.xs)
                Image(systemName: "chevron.right").accessibilityHidden(true)
            }
            .font(Font.aven.caption)
            .foregroundStyle(Color.aven.mutedForeground)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Next run")
        .accessibilityValue(value)
        .accessibilityIdentifier("composerNextRunModel")
    }
}

#if DEBUG
#Preview("Idle composer with next-run model") {
    @Previewable @State var draft = ""
    let provider = MockModelCatalog.providers[0]
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.idle,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: nil,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {},
            showsFollowUp: true,
            nextRunSelection: ThreadModelSelection(
                providerID: provider.id, providerName: provider.name, model: provider.models[0], effort: "high"),
            onPickNextRunModel: {}
        )
    }
    .previewChrome()
}
#endif
