import SwiftUI

/// New thread (PRD v0.2 F-40): a project, a runner when there is a choice, and what the agent
/// should do. Start makes the thread and sends the prompt; the thread opens once the agent was
/// asked to start.
struct NewThreadSheet: View {
    @State private var model: NewThreadViewModel
    @State private var showsModelPicker = false
    @State private var restoresPromptFocus = false
    @State private var isSuggestionEditorFocused = false
    @State private var confirmsDiscard = false
    /// Called with the new thread once its first message went.
    let onStarted: (SessionSummary) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isPromptFocused: Bool

    init(model: NewThreadViewModel, onStarted: @escaping (SessionSummary) -> Void) {
        _model = State(initialValue: model)
        self.onStarted = onStarted
    }

    var body: some View {
        NavigationStack {
            content
                .scrollContentBackground(.hidden)
                .background(Color.aven.background)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let reason = model.readOnlyReason {
                        ThreadReadOnlyBanner(reason: reason)
                            .padding(.horizontal, AvenSpacing.screenInset)
                    }
                }
                .navigationTitle("New thread")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .presentationBackground(Color.aven.background)
        .interactiveDismissDisabled(model.isStarting || model.isImportingPhotos || model.hasDraft)
        .confirmationDialog("Discard this draft?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
            Button("Discard draft", role: .destructive) {
                model.discardDraft()
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text(
                model.created == nil
                    ? "Your message and attachments will be removed."
                    : "Your message and attachments will be removed. The thread already created will stay in your project.")
        }
        .sheet(isPresented: $showsModelPicker, onDismiss: restorePromptFocus) {
            ModelPicker(catalog: model.modelCatalog, selection: $model.selectedModel) { await model.loadModelCatalog() }
        }
        .task { if model.phase == .loading { await model.load() } }
        .accessibilityIdentifier("newSessionSheet")
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView().accessibilityLabel("Loading projects")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            StateView(
                title: "Couldn't load projects",
                systemImage: "exclamationmark.triangle",
                message: Text(message),
                action: .init(title: "Retry", identifier: "newThreadRetry") { Task { await model.load() } }
            )
        case .ready:
            form
        }
    }

    private var form: some View {
        Form {
            if let error = model.error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.aven.failed)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("newThreadError")
                }
            }

            Section("What should the agent do?") {
                promptEditor
            }

            modelSection
            if model.supportsPhotos {
                Section {
                    ComposerPhotoStrip(model: model)
                    if let error = model.photoImportError {
                        Text(error).font(Font.aven.caption).foregroundStyle(Color.aven.failed)
                            .accessibilityIdentifier("newThreadPhotoError")
                    }
                    ComposerPhotoPickerButton(model: model)
                }
            }
            if let created = model.created {
                Section("Thread destination") {
                    LabeledContent("Project", value: created.projectName)
                        .accessibilityIdentifier("newThreadLockedProject")
                    LabeledContent("Runner", value: created.runnerName ?? "Assigned by the server")
                        .accessibilityIdentifier("newThreadLockedRunner")
                    Label("Destination locked", systemImage: "lock")
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                        .accessibilityIdentifier("newThreadDestinationLocked")
                }
            } else {
                projectSection
            }

            if model.showsRunnerPicker, model.selectedProject != nil {
                Section {
                    Picker("Runner", selection: $model.selectedRunnerId) {
                        Text(model.projectRunner.map { "Project's runner (\($0.name))" } ?? "Project's runner").tag(String?.none)
                        ForEach(model.runners) { runner in
                            Label(runner.name, systemImage: runner.isCloud ? "cloud" : "desktopcomputer").tag(Optional(runner.id))
                        }
                    }
                    .disabled(!model.canChangeTarget)
                    .accessibilityIdentifier("newThreadRunner")
                } footer: {
                    Text("Where the agent works. Aven Cloud starts a fresh sandbox.")
                }
            }
        }
        .scrollDismissesKeyboard(.never)
    }

    @ViewBuilder private var promptEditor: some View {
        let placeholder = "e.g. Fix the auth refresh bug and add a test"
        let minimumLines = dynamicTypeSize.isAccessibilitySize ? 2 : 4
        if model.supportsSuggestions {
            ComposerSuggestionEditor(
                prompt: placeholder, identifier: "newThreadPrompt", minimumLines: minimumLines,
                maximumLines: 10, allowsFiles: model.workspaceReady, text: $model.prompt, focused: $isSuggestionEditorFocused,
                enabled: !model.isStarting && model.readOnlyReason == nil, search: model.searchSuggestions)
        } else {
            TextField(placeholder, text: $model.prompt, axis: .vertical)
                .font(Font.aven.message)
                .lineLimit(minimumLines...10)
                .focused($isPromptFocused)
                .disabled(model.isStarting || model.readOnlyReason != nil)
                .accessibilityIdentifier("newThreadPrompt")
        }
    }

    private var modelSection: some View {
        Section("Model") {
            let selection = model.selectedModel
            let title = ThreadOverview.modelText(model: selection?.model.name, effort: selection?.resolvedEffort) ?? "Server default"
            Button {
                restoresPromptFocus = model.supportsSuggestions ? isSuggestionEditorFocused : isPromptFocused
                clearPromptFocus()
                showsModelPicker = true
            } label: {
                HStack(spacing: AvenSpacing.sm) {
                    VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                        Text(title)
                            .foregroundStyle(Color.aven.foreground)
                        if let selection {
                            Text(selection.providerName).font(Font.aven.caption)
                                .foregroundStyle(Color.aven.foregroundSoft)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: AvenSpacing.xs)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.aven.mutedForeground)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: AvenSpacing.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isStarting || model.readOnlyReason != nil)
            .accessibilityLabel("Model")
            .accessibilityValue(selection.map { "\(title), \($0.providerName)" } ?? title)
            .accessibilityIdentifier("newThreadModel")
        }
    }

    private func restorePromptFocus() {
        defer { restoresPromptFocus = false }
        if restoresPromptFocus, !model.isStarting, model.readOnlyReason == nil {
            if model.supportsSuggestions { isSuggestionEditorFocused = true } else { isPromptFocused = true }
        }
    }

    private func clearPromptFocus() {
        isPromptFocused = false
        isSuggestionEditorFocused = false
    }

    private var projectSection: some View {
        Section {
            if model.projects.count > 6 {
                TextField("Search projects", text: $model.search)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("newThreadProjectSearch")
            }
            ForEach(model.visibleProjects) { project in
                Button {
                    model.selectedProjectId = project.id
                } label: {
                    HStack {
                        Text(project.name)
                            .font(Font.aven.meta)
                            .foregroundStyle(Color.aven.foreground)
                        Spacer()
                        if model.selectedProjectId == project.id {
                            Image(systemName: "checkmark").foregroundStyle(Color.aven.foreground)
                        }
                    }
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!model.canChangeTarget)
                .accessibilityAddTraits(model.selectedProjectId == project.id ? .isSelected : [])
                .accessibilityIdentifier("newThreadProject.\(project.id)")
            }
            if model.visibleProjects.isEmpty {
                Text(model.projects.isEmpty ? "No projects yet. Create one on the web." : "No matching projects.")
                    .foregroundStyle(Color.aven.mutedForeground)
            }
        } header: {
            Text("Project")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(model.hasDraft ? "Discard" : "Cancel") {
                if model.hasDraft { confirmsDiscard = true } else { dismiss() }
            }
            .disabled(model.isStarting || model.isImportingPhotos)
            .accessibilityIdentifier("newThreadCancel")
        }
        ToolbarItem(placement: .confirmationAction) {
            if model.isStarting {
                ProgressView().accessibilityLabel("Starting the agent")
            } else {
                Button("Start") {
                    clearPromptFocus()
                    Task {
                        if let thread = await model.start() { onStarted(thread) }
                    }
                }
                .disabled(!model.canStart)
                .accessibilityHint(
                    model.readOnlyReason?.message
                        ?? (model.created == nil ? "Creates the thread and starts the agent" : "Tries the first message again")
                )
                .accessibilityIdentifier("newThreadStart")
            }
        }
    }
}

#if DEBUG
#Preview("New thread") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            NewThreadSheet(model: NewThreadViewModel(service: PreviewData.service())) { _ in }
        }
        .previewChrome()
}

#Preview("Draft photo and skill at AX3") {
    let model = NewThreadViewModel(service: PreviewData.service())
    Color.clear
        .sheet(isPresented: .constant(true)) {
            NewThreadSheet(model: model) { _ in }
                .environment(\.dynamicTypeSize, .accessibility3)
                .task {
                    model.prompt = "/summarize the test changes"
                    await model.importPhotos(count: 1) { _ in MockComposerPhotoPicker.photo(named: "limiter-before.png") }
                }
        }
        .previewChrome()
}

#Preview("Offline") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            NewThreadSheet(model: NewThreadViewModel(service: PreviewData.service(.offline))) { _ in }
        }
        .previewChrome()
}
#endif
