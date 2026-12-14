import SwiftUI

/// Answers several questions one at a time (Aven `ask_user`, PRD v0.2 F-20/F-21), following the
/// web `question-form`: a step bar, choices as rows, a typed answer when allowed, Back and
/// Next, and a review step before Send. Decline asks first, because it stops the run.
struct QuestionFormSheet: View {
    let pending: PendingInput
    let isSending: Bool
    let error: String?
    let onSubmit: ([InputAnswer]) async -> Bool
    let onDecline: () async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var steps: QuestionSteps
    @State private var confirmsDecline = false

    init(
        pending: PendingInput,
        isSending: Bool,
        error: String?,
        onSubmit: @escaping ([InputAnswer]) async -> Bool,
        onDecline: @escaping () async -> Bool
    ) {
        self.pending = pending
        self.isSending = isSending
        self.error = error
        self.onSubmit = onSubmit
        self.onDecline = onDecline
        _steps = State(initialValue: QuestionSteps(questions: pending.questions))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AvenSpacing.md) {
                    StepBar(steps: steps)
                    if steps.isReviewing {
                        review
                    } else if let question = steps.current {
                        QuestionStep(question: question, steps: $steps, isDisabled: isSending)
                            .id(question.id)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.failed)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("questionFormError")
                    }
                }
                .padding(AvenSpacing.screenInset)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .background(Color.aven.background)
            .navigationTitle("Answer the agent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(isSending)
                }
            }
            .confirmationDialog("Decline the questions?", isPresented: $confirmsDecline, titleVisibility: .visible) {
                Button("Decline and stop the run", role: .destructive) {
                    Task { if await onDecline() { dismiss() } }
                }
                .accessibilityIdentifier("confirmDecline")
            } message: {
                Text("The agent stops. You can continue the thread later from the web.")
            }
        }
        // With large text a half-height sheet shows barely one choice.
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground(Color.aven.background)
        .interactiveDismissDisabled(isSending)
        .accessibilityIdentifier("questionFormSheet")
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            ForEach(steps.questions) { question in
                Button {
                    steps.edit(question)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(question.text)
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.mutedForeground)
                        Text(steps.shownAnswer(for: question))
                            .font(Font.aven.body)
                            .foregroundStyle(Color.aven.foreground)
                    }
                    .frame(maxWidth: .infinity, minHeight: AvenSpacing.minTapTarget, alignment: .leading)
                    .padding(AvenSpacing.sm)
                    .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .disabled(isSending)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Changes this answer")
                .accessibilityIdentifier("reviewAnswer.\(question.id)")
            }
        }
    }

    /// One row; at accessibility sizes the main action gets its own full-width line above
    /// Back and Decline, so no label breaks mid-word.
    @ViewBuilder
    private var actions: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                    primaryAction.frame(maxWidth: .infinity)
                    HStack(spacing: AvenSpacing.md) { secondaryActions }
                }
            } else {
                HStack(spacing: AvenSpacing.md) {
                    secondaryActions
                    Spacer(minLength: AvenSpacing.xs)
                    primaryAction
                }
            }
        }
        .font(Font.aven.button)
        .padding(.horizontal, AvenSpacing.screenInset)
        .padding(.vertical, AvenSpacing.xs)
        .background(Color.aven.background)
    }

    @ViewBuilder
    private var secondaryActions: some View {
        if steps.step > 0 {
            Button("Back", systemImage: "chevron.left") { steps.back() }
                .buttonStyle(TapTargetStyle())
                .disabled(isSending)
                .accessibilityIdentifier("questionFormBack")
        }
        Button("Decline", role: .destructive) { confirmsDecline = true }
            .buttonStyle(TapTargetStyle())
            .foregroundStyle(Color.aven.failed)
            .disabled(isSending)
            .accessibilityHint("Declines the questions and stops the run")
            .accessibilityIdentifier("questionFormDecline")
    }

    @ViewBuilder
    private var primaryAction: some View {
        if isSending {
            ProgressView()
                .frame(minWidth: AvenSpacing.minTapTarget, minHeight: AvenSpacing.minTapTarget)
                .accessibilityLabel("Sending answers")
        } else if steps.isReviewing || !steps.hasReview {
            Button {
                Task { if await onSubmit(steps.answers) { dismiss() } }
            } label: {
                Label("Send", systemImage: "arrow.up")
                    .padding(.horizontal, AvenSpacing.sm)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: AvenSpacing.minTapTarget)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.aven.primary)
            .foregroundStyle(Color.aven.onPrimary)
            .disabled(!steps.canSend)
            .accessibilityIdentifier("questionFormSend")
        } else {
            Button {
                steps.next()
            } label: {
                Label("Next", systemImage: "chevron.right")
                    .labelStyle(TrailingIconLabelStyle())
                    .padding(.horizontal, AvenSpacing.sm)
                    .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: AvenSpacing.minTapTarget)
            }
            .buttonStyle(.bordered)
            .disabled(!steps.isCurrentAnswered)
            .accessibilityIdentifier("questionFormNext")
        }
    }
}

/// Short bars, one per question, filled up to the current step. Read as "Question 2 of 3".
private struct StepBar: View {
    let steps: QuestionSteps

    var body: some View {
        HStack(spacing: AvenSpacing.xs) {
            Text(steps.progressLabel)
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.mutedForeground)
            Spacer(minLength: AvenSpacing.xs)
            if steps.hasReview {
                HStack(spacing: 4) {
                    ForEach(steps.questions.indices, id: \.self) { index in
                        Capsule()
                            .fill(index <= steps.step ? Color.aven.foreground.opacity(0.7) : Color.aven.foreground.opacity(0.1))
                            .frame(width: 16, height: 4)
                    }
                }
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("questionFormProgress")
    }
}

/// One question: its text, its choices as full-width rows, and a typed answer when allowed.
private struct QuestionStep: View {
    let question: InputQuestion
    @Binding var steps: QuestionSteps
    let isDisabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.sm) {
            Text(question.text)
                .font(Font.aven.panelTitle)
                .foregroundStyle(Color.aven.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            ForEach(question.choices, id: \.value) { choice in
                ChoiceRow(label: choice.label, isSelected: steps.selectedChoice(for: question) == choice.value) {
                    steps.choose(choice)
                }
                .disabled(isDisabled)
            }

            if question.acceptsFreeText {
                TextField(
                    question.choices.isEmpty ? "Your answer" : "Or write your own answer",
                    text: Binding(get: { steps.draft(for: question).custom }, set: { steps.write($0) }),
                    axis: .vertical
                )
                .font(Font.aven.message)
                .lineLimit(1...4)
                .padding(AvenSpacing.sm)
                .frame(minHeight: AvenSpacing.minTapTarget)
                .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 6, style: .continuous))
                .disabled(isDisabled)
                .accessibilityIdentifier("questionFormField")
            }
        }
    }
}

/// A choice the person can pick. The selected one has a filled check, not only a colour.
struct ChoiceRow: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AvenSpacing.xs) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.aven.needsYou : Color.aven.mutedForeground)
                Text(label)
                    .font(Font.aven.body)
                    .foregroundStyle(Color.aven.foreground)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, AvenSpacing.sm)
            .padding(.vertical, 10)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .background(
                isSelected ? Color.aven.needsYouFill : Color.aven.card,
                in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 6, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 6, style: .continuous)
                    .strokeBorder(isSelected ? Color.aven.needsYouLine : Color.clear, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
        .accessibilityHint("Picks this answer")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("choice.\(label)")
    }
}

/// Title first, icon after, for "Next ›".
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}

#if DEBUG
#Preview("Several questions") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            QuestionFormSheet(
                pending: PreviewData.severalQuestions, isSending: false, error: nil, onSubmit: { _ in true }, onDecline: { true })
        }
        .previewChrome()
}

#Preview("Sending") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            QuestionFormSheet(
                pending: PreviewData.severalQuestions, isSending: true, error: nil, onSubmit: { _ in true }, onDecline: { true })
        }
        .previewChrome()
}

#Preview("Failed, try again") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            QuestionFormSheet(
                pending: PreviewData.severalQuestions,
                isSending: false,
                error: "Can't reach your Aven server. Check the address and your network connection.",
                onSubmit: { _ in false },
                onDecline: { false }
            )
        }
        .previewChrome()
}

#Preview("AX3") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            QuestionFormSheet(
                pending: PreviewData.severalQuestions, isSending: false, error: nil, onSubmit: { _ in true }, onDecline: { true })
        }
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
