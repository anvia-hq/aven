import SwiftUI

/// The box under a thread (PRD v0.2 §5.3). While the agent waits on the person it offers the
/// question's choices as chips, a typed answer when one is allowed, a form for several questions
/// or a secret, and Decline. While the agent works, a typed message steers it (F-23).
/// On an idle thread, the composer sends an ordinary follow-up.
struct ThreadComposer: View {
    let session: SessionSummary
    let modelLabel: String?
    let pendingInput: PendingInput?
    @Binding var draft: String
    let canSend: Bool
    let isSending: Bool
    let error: String?
    var notice: String?
    /// The choice being sent; its chip reads as selected.
    var sendingChoice: String?
    let onSend: () -> Void
    let onChoose: (InputQuestion.Choice) -> Void
    let onOpenForm: () -> Void
    let onDecline: () -> Void
    /// Offered next to `error` when the current draft or answer can be sent again.
    var onRetry: (() -> Void)?
    /// The agent works and a typed message steers it.
    var isSteering = false
    var showsFollowUp = false
    var nextRunSelection: ThreadModelSelection?
    var onPickNextRunModel: (() -> Void)?
    var messageFocus: FocusState<Bool>.Binding?
    var suggestionEditorFocus: Binding<Bool>?
    var messageModel: ThreadDetailViewModel?
    var readOnlyReason: ThreadReadOnlyReason? = nil

    @FocusState private var isFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The single question answered inline, when there is exactly one.
    private var single: InputQuestion? {
        guard let pendingInput, pendingInput.kind == .question, pendingInput.questions.count == 1 else { return nil }
        return pendingInput.questions[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error, readOnlyReason == nil {
                errorRow(error)
            }

            if let pendingInput {
                input(for: pendingInput)
            } else if let notice {
                Label(notice, systemImage: "checkmark.circle")
                    .labelStyle(CompactLabelStyle())
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.foregroundSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("composerNotice")
            } else if !showsFollowUp {
                Text(statusNote)
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.mutedForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("composerNote")
                if isSteering {
                    messageField("Steer the run…").disabled(isSending)
                }
            }
            if showsFollowUp {
                messageField("Write a follow-up…")
                    .disabled(isSending)
                if let onPickNextRunModel {
                    NextRunModelButton(selection: nextRunSelection, action: onPickNextRunModel)
                        .disabled(isSending)
                }
            }
            if let messageModel, messageModel.showsPhotoComposer { ComposerPhotoStrip(model: messageModel) }
            footer
        }
        .padding(.horizontal, AvenSpacing.sm)
        .padding(.top, AvenSpacing.sm)
        .padding(.bottom, 2)
        .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.composerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.composerRadius, style: .continuous)
                .strokeBorder(pendingInput == nil ? Color.aven.border : Color.aven.needsYouLine, lineWidth: 1)
        }
        .padding(.horizontal, AvenSpacing.screenInset)
        .padding(.top, AvenSpacing.xs)
        .padding(.bottom, AvenSpacing.xs)
        .background(Color.aven.background)
        .onSubmit(onSend)
        .disabled(readOnlyReason != nil)
        .onChange(of: readOnlyReason) { _, reason in
            if reason != nil { (messageFocus ?? $isFocused).wrappedValue = false }
        }
    }

    // MARK: - Input

    @ViewBuilder private func messageField(_ prompt: String) -> some View {
        if let messageModel, let suggestionEditorFocus, messageModel.showsComposerSuggestions, pendingInput == nil {
            ComposerSuggestionEditor(
                prompt: prompt, text: $draft, focused: suggestionEditorFocus, enabled: readOnlyReason == nil && !isSending,
                search: messageModel.searchComposerSuggestions)
        } else {
            TextField(prompt, text: $draft, axis: .vertical)
                .font(Font.aven.message)
                .foregroundStyle(Color.aven.foreground)
                .lineLimit(1...5)
                .focused(messageFocus ?? $isFocused)
                .submitLabel(.send)
                .accessibilityIdentifier("composerField")
        }
    }

    @ViewBuilder
    private func input(for pending: PendingInput) -> some View {
        if let single {
            if !single.choices.isEmpty {
                ChoiceChips(choices: single.choices, selected: sendingChoice, isDisabled: isSending, onChoose: onChoose)
            }
            if single.acceptsFreeText {
                messageField(single.choices.isEmpty ? "Answer…" : "Or write your own…")
            }
        } else {
            Button(action: onOpenForm) {
                Label(
                    pending.kind == .secret
                        ? (session.isCreatedByViewer ? "Add secret" : "See the secret request")
                        : "Answer \(pending.questions.count) questions",
                    systemImage: pending.kind.symbolName
                )
                .font(Font.aven.button)
                .foregroundStyle(Color.aven.onNeedsYou)
                .frame(maxWidth: .infinity, minHeight: AvenSpacing.minTapTarget)
                .background(Color.aven.needsYou, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 4, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .disabled(isSending)
            .accessibilityIdentifier("composerOpenForm")
        }
    }

    private func errorRow(_ error: String) -> some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AvenSpacing.xs))
        return layout {
            Label(error, systemImage: "exclamationmark.triangle")
                .labelStyle(CompactLabelStyle())
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.failed)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("composerError")
            if let onRetry {
                Button("Try again", action: onRetry)
                    .buttonStyle(TapTargetStyle())
                    .font(Font.aven.chip)
                    .foregroundStyle(Color.aven.foreground)
                    .disabled(isSending || (showsFollowUp && !canSend))
                    .accessibilityHint(showsFollowUp || isSteering ? "Sends the message again" : "Sends the answer again")
                    .accessibilityIdentifier("composerRetry")
            }
        }
    }

    /// Project and model on the left, actions on the right; at accessibility sizes the labels
    /// get their own lines above the actions so nothing is cut off.
    private var footer: some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: AvenSpacing.xs))
        return layout {
            footerLabels
            HStack(spacing: AvenSpacing.xs) {
                if let messageModel, messageModel.showsPhotoComposer { ComposerPhotoPickerButton(model: messageModel) }
                Spacer(minLength: 0)
                footerActions
            }
        }
    }

    /// The model label gives way to Decline on one line; stacked, there is room for both.
    @ViewBuilder
    private var footerLabels: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: AvenSpacing.xs))
        layout {
            Label(session.projectName, systemImage: "folder")
                .labelStyle(CompactLabelStyle())
                .lineLimit(stacked ? nil : 1)
            if let modelLabel, !showsFollowUp, stacked || pendingInput?.kind != .question {
                Text(modelLabel).lineLimit(stacked ? nil : 1)
                    .fixedSize(horizontal: false, vertical: stacked)
                    .accessibilityLabel(isSteering ? "Active model, \(modelLabel)" : modelLabel)
                    .accessibilityIdentifier(ifPresent: isSteering ? "activeRunModel" : nil)
            }
        }
        .font(Font.aven.caption)
        .foregroundStyle(Color.aven.mutedForeground)
        .layoutPriority(1)
    }

    @ViewBuilder
    private var footerActions: some View {
        if pendingInput?.kind == .question {
            Button("Decline", role: .destructive, action: onDecline)
                .buttonStyle(TapTargetStyle())
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.failed)
                .disabled(isSending)
                .accessibilityHint("Declines the question and stops the run")
                .accessibilityIdentifier("composerDecline")
        }
        if single?.acceptsFreeText == true || (pendingInput == nil && (isSteering || showsFollowUp)) {
            sendButton
        } else if isSending {
            ProgressView().controlSize(.small).frame(minWidth: AvenSpacing.minTapTarget, minHeight: AvenSpacing.minTapTarget)
        }
    }

    private var sendButton: some View {
        Button(action: onSend) {
            if showsFollowUp && isSending {
                HStack(spacing: AvenSpacing.xs) {
                    ProgressView().controlSize(.small).tint(Color.aven.foregroundSoft)
                    Text("Sending…")
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.foregroundSoft)
                }
                .fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: AvenSpacing.minTapTarget)
            } else {
                ZStack {
                    Circle().fill(canSend ? Color.aven.foreground : Color.aven.control)
                    if isSending {
                        ProgressView().controlSize(.mini).tint(Color.aven.background)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(canSend ? Color.aven.background : Color.aven.mutedForeground)
                    }
                }
                .frame(width: 30, height: 30)
                .frame(minWidth: AvenSpacing.minTapTarget, minHeight: AvenSpacing.minTapTarget)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .accessibilityLabel(sendLabel)
        .accessibilityIdentifier("composerSend")
    }

    private var sendLabel: String {
        if isSending && (showsFollowUp || isSteering) { return "Sending message" }
        if showsFollowUp { return "Send message" }
        if isSteering { return "Send to the agent" }
        return isSending ? "Sending answer" : "Send answer"
    }

    private var statusNote: String {
        switch session.status {
        case .needsInput: "Loading what the agent needs…"
        case .running:
            isSteering
                ? "The agent is working. A message reaches it at its next step."
                : "The agent is working. You can answer when it needs you."
        case .notStarted: "This thread hasn't started yet."
        case .failed: "The last run failed. Continue it from the web."
        case .idle: "This shared thread is read-only."
        }
    }
}

#if DEBUG
#Preview("Question with choices") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.singleQuestion,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Free answer, typed") {
    @Previewable @State var draft = "About a minute"
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.freeQuestion,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Several questions") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.severalQuestions,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Secret request") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnSecret,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.secret,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Sending") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.singleQuestion,
            draft: $draft,
            canSend: !draft.isEmpty,
            isSending: true,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Sending a choice") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.singleQuestion,
            draft: $draft,
            canSend: false,
            isSending: true,
            error: nil,
            sendingChoice: "Near expiry",
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Failed, try again") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.singleQuestion,
            draft: $draft,
            canSend: false,
            isSending: false,
            error: "Can't reach your Aven server. Check the address and your network connection.",
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {},
            onRetry: {}
        )
    }
    .previewChrome()
}

#Preview("Already answered") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: nil,
            draft: $draft,
            canSend: false,
            isSending: false,
            error: nil,
            notice: "This was already answered, or the agent stopped waiting.",
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
}

#Preview("Question at AX3") {
    @Previewable @State var draft = ""
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.waitingOnQuestion,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: PreviewData.singleQuestion,
            draft: $draft,
            canSend: false,
            isSending: false,
            error: nil,
            onSend: {},
            onChoose: { _ in },
            onOpenForm: {},
            onDecline: {}
        )
    }
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}

#Preview("Agent working, steering") {
    @Previewable @State var draft = "Use the existing token bucket instead"
    VStack {
        Spacer()
        ThreadComposer(
            session: PreviewData.running,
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
            isSteering: true
        )
    }
    .previewChrome()
}

#endif
