import SwiftUI

/// Fills the agent's request for a secret (Aven `request_secret`, PRD v0.2 F-22), following the
/// web `secret-form`: what the agent needs and why, masked fields, where to keep the value, and
/// Save or continue without it. The agent never sees the value and the app never shows it
/// again; the fields are cleared when the sheet closes. Only the thread's creator can answer,
/// so for anyone else the sheet only says what is needed.
struct SecretFormSheet: View {
    let pending: PendingInput
    let isCreatedByViewer: Bool
    let creatorName: String?
    let isSending: Bool
    let error: String?
    let onSave: ([InputAnswer], SecretScope) async -> Bool
    let onSkip: () async -> Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var draft = SecretDraft()
    @State private var scope: SecretScope = .project

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("The agent needs a secret. It won't see the value.", systemImage: "lock")
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
                .listRowBackground(Color.clear)

                ForEach(pending.questions) { question in
                    Section {
                        request(question)
                    }
                }

                if isCreatedByViewer {
                    editableSections
                } else {
                    Section {
                        Label(creatorOnlyText, systemImage: "person.crop.circle.badge.exclamationmark")
                            .font(Font.aven.body)
                            .foregroundStyle(Color.aven.foregroundSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("secretCreatorOnly")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle("Secret needed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        // Full height: the field, the scope and Skip stay in view above the keyboard.
        .presentationDetents([.large])
        .presentationBackground(Color.aven.background)
        .interactiveDismissDisabled(isSending)
        .onDisappear { draft = SecretDraft() }
        .accessibilityIdentifier("secretFormSheet")
    }

    private var creatorOnlyText: String {
        if let creatorName {
            return "Only the thread's creator, \(creatorName), can provide this secret."
        }
        return "Only the thread's creator can provide this secret."
    }

    @ViewBuilder
    private func request(_ question: InputQuestion) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(question.text)
                .font(Font.aven.body)
                .foregroundStyle(Color.aven.foreground)
                .fixedSize(horizontal: false, vertical: true)
            Text(question.id)
                .font(Font.aven.code)
                .foregroundStyle(Color.aven.mutedForeground)
        }
        .accessibilityElement(children: .combine)
        if isCreatedByViewer {
            SecureField("Paste it here", text: Binding(get: { draft.values[question.id] ?? "" }, set: { draft.values[question.id] = $0 }))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .privacySensitive()
                .disabled(isSending)
                .accessibilityLabel("\(question.text), \(question.id)")
                .accessibilityIdentifier("secretField.\(question.id)")
        }
    }

    @ViewBuilder
    private var editableSections: some View {
        Section {
            // A segmented control keeps its text small; with large text, a list of choices.
            if dynamicTypeSize.isAccessibilitySize {
                scopePicker.pickerStyle(.inline).labelsHidden()
            } else {
                scopePicker.pickerStyle(.segmented)
            }
        } header: {
            Text("Keep it for")
        } footer: {
            Text(
                scope == .project
                    ? "Saved as a secret variable of this project; the agent can use it in later threads too."
                    : "Saved as your personal secret variable; only your threads can use it.")
        }

        if let error {
            Section {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.aven.failed)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("secretError")
            }
        }

        Section {
            Button("Continue without it") {
                Task { if await onSkip() { dismiss() } }
            }
            .disabled(isSending)
            .accessibilityIdentifier("secretSkip")
        } footer: {
            Text("The agent goes on without the secret.")
        }
    }

    private var scopePicker: some View {
        Picker("Keep it for", selection: $scope) {
            Text("This project").tag(SecretScope.project)
            Text("Only me").tag(SecretScope.personal)
        }
        .disabled(isSending)
        .accessibilityIdentifier("secretScope")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(isCreatedByViewer ? "Cancel" : "Close") { dismiss() }
                .disabled(isSending)
        }
        if isCreatedByViewer {
            ToolbarItem(placement: .confirmationAction) {
                if isSending {
                    ProgressView().accessibilityLabel("Saving the secret")
                } else {
                    let answers = draft.answers(for: pending.questions)
                    Button("Save") {
                        guard let answers else { return }
                        Task { if await onSave(answers, scope) { dismiss() } }
                    }
                    .disabled(answers == nil)
                    .accessibilityHint("Stores the secret and lets the agent continue")
                    .accessibilityIdentifier("secretSave")
                }
            }
        }
    }
}

#if DEBUG
@MainActor private func secretSheet(created: Bool = true, sending: Bool = false, error: String? = nil) -> some View {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            SecretFormSheet(
                pending: PreviewData.secret,
                isCreatedByViewer: created,
                creatorName: created ? nil : "Sam Rivera",
                isSending: sending,
                error: error,
                onSave: { _, _ in true },
                onSkip: { true }
            )
        }
        .previewChrome()
}

#Preview("Secret request") { secretSheet() }
#Preview("Saving") { secretSheet(sending: true) }
#Preview("Rejected") { secretSheet(error: "SENTRY DSN cannot be a variable name") }
#Preview("Not the creator") { secretSheet(created: false) }
#endif
