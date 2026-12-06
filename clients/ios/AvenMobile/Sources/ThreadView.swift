import AvenKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ThreadView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var thread: ThreadModel
    @State private var draft = ""
    @State private var selectedProviderId = ""
    @State private var selectedModelId = ""
    @State private var selectedEffort = ""
    @State private var attachments: [PendingAttachment] = []
    @State private var showAttachMenu = false
    @State private var showModelMenu = false
    @State private var showEffortMenu = false
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showRename = false
    @State private var renameDraft = ""
    @State private var pinnedToBottom = true

    init(threadId: String, client: APIClient) {
        _thread = State(initialValue: ThreadModel(threadId: threadId, client: client))
    }

    private var summary: ThreadSummary? {
        model.thread(for: thread.threadId)
    }

    private var title: String {
        summary?.title ?? thread.detail?.title ?? "Thread"
    }

    private var project: Project? {
        let projectId = summary?.projectId ?? thread.detail?.projectId
        guard let projectId else { return nil }
        return model.projects.first { $0.id == projectId }
    }

    private var projectSubtitle: String? {
        guard let project else { return nil }
        if let directory = project.directory, !directory.isEmpty {
            return directory
        }
        if let repo = project.repoFullName, !repo.isEmpty {
            return repo
        }
        return project.name
    }

    private var isAwaitingAnswer: Bool {
        thread.transcript.pendingQuestionTool != nil
    }

    private var visibleMessages: [Message] {
        thread.displayMessages().filter { message in
            message.parts.contains { part in
                switch part {
                case .text(let value):
                    return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                case .reasoning:
                    return false
                case .tool:
                    return true
                }
            }
        }
    }

    private var streamProgressToken: Int {
        let last = visibleMessages.last
        let partChars = last?.parts.reduce(0) { sum, part in
            switch part {
            case .text(let s), .reasoning(let s): return sum + s.count
            case .tool(let t): return sum + (t.output?.count ?? 0) + (t.status == .running ? 1 : 2)
            }
        } ?? 0
        return visibleMessages.count * 100_000 + (last?.parts.count ?? 0) * 1_000 + partChars
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if thread.hidden > 0 {
                        Button {
                            Task { await thread.loadEarlier() }
                        } label: {
                            HStack(spacing: 8) {
                                if thread.loadingEarlier {
                                    ProgressView().controlSize(.small)
                                }
                                Text(thread.loadingEarlier ? "Loading earlier…" : "Load earlier messages (\(thread.hidden))")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .liquidGlassInteractive(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                        .disabled(thread.loadingEarlier)
                    }

                    if !thread.loaded {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.top, 48)
                    } else if visibleMessages.isEmpty {
                        ContentUnavailableView(
                            "Ready when you are",
                            systemImage: "bubble.left.and.text.bubble.right",
                            description: Text("Send a message to start the agent in this workspace.")
                        )
                        .padding(.top, 36)
                    } else {
                        ForEach(visibleMessages) { message in
                            MessageView(
                                message: message,
                                live: thread.transcript.running && message.id == visibleMessages.last?.id
                            )
                            .id(message.id)
                        }
                    }

                    if thread.transcript.running {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Working…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 4)
                    }

                    if let error = thread.errorMessage {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Color.clear
                        .frame(height: 8)
                        .id("bottom")
                        .onAppear { pinnedToBottom = true }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(
                DragGesture(minimumDistance: 8).onChanged { value in
                    if value.translation.height > 8 {
                        pinnedToBottom = false
                    }
                }
            )
            .onChange(of: thread.loaded) { _, loaded in
                if loaded {
                    pinnedToBottom = true
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: thread.transcript.messages.count) {
                pinnedToBottom = true
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: thread.transcript.running) { _, running in
                if running { pinnedToBottom = true }
                if pinnedToBottom {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: streamProgressToken) {
                if pinnedToBottom {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let askTool = thread.transcript.pendingQuestionTool,
                let questions = askTool.questions
            {
                AskUserCard(questions: questions, submitting: thread.sending) { answers in
                    Task {
                        await thread.answer(
                            answers,
                            providerId: selectedProviderId.isEmpty ? nil : selectedProviderId,
                            modelId: selectedModelId.isEmpty ? nil : selectedModelId,
                            reasoningEffort: effortLevels.isEmpty ? nil : activeEffort
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            } else {
                composer
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 1) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                    if let projectSubtitle {
                        Text(projectSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let current = summary {
                    Menu {
                        Button {
                            renameDraft = current.title
                            showRename = true
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button {
                            Task { await model.togglePin(current) }
                        } label: {
                            Label(
                                current.isPinned ? "Unpin" : "Pin",
                                systemImage: current.isPinned ? "pin.slash" : "pin"
                            )
                        }
                        Divider()
                        Button(role: current.isArchived ? nil : .destructive) {
                            Task {
                                await model.setArchived(current, archived: !current.isArchived)
                                if !current.isArchived { dismiss() }
                            }
                        } label: {
                            Label(
                                current.isArchived ? "Restore" : "Archive",
                                systemImage: current.isArchived ? "arrow.uturn.backward" : "archivebox"
                            )
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .alert("Rename thread", isPresented: $showRename) {
            TextField("Title", text: $renameDraft)
            Button("Save") {
                if let current = summary {
                    let next = renameDraft
                    Task { await model.renameThread(current, title: next) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: max(1, 10 - attachments.count),
            matching: .images
        )
        .onChange(of: selectedPhotoItems) {
            let items = selectedPhotoItems
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            Task { await loadPhotos(items) }
        }
        .onAppear { thread.attach() }
        .onDisappear { thread.detach() }
    }

    private var effectiveProvider: ProviderSummary? {
        if !selectedProviderId.isEmpty {
            return model.providers.first(where: { $0.id == selectedProviderId })
        }
        return model.providers.first(where: { $0.isDefault }) ?? model.providers.first
    }

    private var effectiveModelId: String? {
        if !selectedModelId.isEmpty { return selectedModelId }
        return effectiveProvider?.modelId
    }

    private var effortLevels: [String] {
        guard let provider = effectiveProvider, let modelId = effectiveModelId else { return [] }
        return model.providerModels[provider.id]?.efforts?[modelId]?.options ?? []
    }

    private var effortFallback: String? {
        guard let provider = effectiveProvider, let modelId = effectiveModelId else { return nil }
        let control = model.providerModels[provider.id]?.efforts?[modelId]
        return control?.defaultValue
            ?? (effortLevels.contains("medium") ? "medium" : effortLevels.first)
    }

    private var activeEffort: String? {
        guard !effortLevels.isEmpty else { return nil }
        if !selectedEffort.isEmpty, effortLevels.contains(selectedEffort) {
            return selectedEffort
        }
        return effortFallback
    }

    private func effortDisplayName(_ level: String) -> String {
        if level == "xhigh" { return "Extra high" }
        return level.prefix(1).uppercased() + level.dropFirst()
    }

    private var selectedModelDisplayName: String? {
        guard !selectedProviderId.isEmpty else { return nil }
        if !selectedModelId.isEmpty {
            return model.modelLabel(providerId: selectedProviderId, modelId: selectedModelId)
        }
        return model.providers.first(where: { $0.id == selectedProviderId })?.name
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showAttachMenu {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        showAttachMenu = false
                        showPhotoPicker = true
                    } label: {
                        Label("Photo Library", systemImage: "photo")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider()
                        .padding(.leading, 14)

                    Button {
                        showAttachMenu = false
                        showFileImporter = true
                    } label: {
                        Label("Choose File", systemImage: "doc")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .frame(width: 210)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottomLeading)))
            }

            if showModelMenu {
                modelMenuPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottomLeading)))
            }

            if showEffortMenu, effortLevels.count > 1 {
                effortMenuPanel
                    .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .bottomLeading)))
            }

            VStack(alignment: .leading, spacing: 10) {
                if !attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(attachments) { item in
                                HStack(spacing: 6) {
                                    if let image = item.thumbnail {
                                        Image(uiImage: image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 20, height: 20)
                                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    } else {
                                        Image(systemName: "doc.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(item.name)
                                        .font(.caption.weight(.medium))
                                        .lineLimit(1)
                                    Button {
                                        attachments.removeAll { $0.id == item.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                }

                TextField(
                    isAwaitingAnswer ? "Answer the question above" : "Message the agent",
                    text: $draft,
                    axis: .vertical
                )
                .font(.body)
                .lineLimit(1...6)
                .disabled(isAwaitingAnswer)
                .frame(minHeight: 34, alignment: .topLeading)
                .padding(.horizontal, 4)

                HStack(spacing: 8) {
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            showModelMenu = false
                            showEffortMenu = false
                            showAttachMenu.toggle()
                        }
                    } label: {
                        Image(systemName: showAttachMenu ? "xmark" : "plus")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                            .background(Color.primary.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Attach file")

                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            showAttachMenu = false
                            showEffortMenu = false
                            showModelMenu.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "cpu")
                                .font(.caption)
                            Text(selectedModelDisplayName ?? "Default model")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .foregroundStyle(selectedProviderId.isEmpty ? .secondary : .primary)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose model")

                    if effortLevels.count > 1, let active = activeEffort {
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                showAttachMenu = false
                                showModelMenu = false
                                showEffortMenu.toggle()
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bolt.fill")
                                    .font(.caption2)
                                Text(effortDisplayName(active))
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Reasoning effort")
                    }

                    Spacer(minLength: 0)

                    if thread.transcript.running {
                        Button {
                            Task { await thread.cancel() }
                        } label: {
                            Image(systemName: "stop.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(.red)
                                .frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("Stop run")
                    } else {
                        let canSend = (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
                            && !thread.sending
                            && !isAwaitingAnswer
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 34))
                                .foregroundStyle(canSend ? Theme.foreground : Color(.tertiaryLabel))
                                .frame(width: 36, height: 36)
                        }
                        .disabled(!canSend)
                        .accessibilityLabel("Send message")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var effortMenuPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("REASONING EFFORT")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 4)

            ForEach(effortLevels, id: \.self) { level in
                Divider().padding(.leading, 14)
                modelMenuRow(
                    title: effortDisplayName(level),
                    selected: level == activeEffort
                ) {
                    selectedEffort = level
                    showEffortMenu = false
                }
            }
        }
        .frame(width: 210)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var modelMenuPanel: some View {
        ViewThatFits(in: .vertical) {
            modelMenuContent
            ScrollView {
                modelMenuContent
            }
            .frame(height: 260)
        }
        .frame(width: 260)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var modelMenuContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            modelMenuRow(
                title: "Default model",
                selected: selectedProviderId.isEmpty && selectedModelId.isEmpty
            ) {
                selectedProviderId = ""
                selectedModelId = ""
                selectedEffort = ""
                showModelMenu = false
            }

            if model.providers.isEmpty {
                Divider().padding(.leading, 14)
                Text("No models configured")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
            } else {
                ForEach(model.providers) { provider in
                    let catalog = model.providerModels[provider.id]?.models ?? []
                    Divider().padding(.leading, 14)

                    if catalog.isEmpty {
                        modelMenuRow(
                            title: provider.name,
                            selected: selectedProviderId == provider.id && selectedModelId.isEmpty
                        ) {
                            selectedProviderId = provider.id
                            selectedModelId = ""
                            selectedEffort = ""
                            showModelMenu = false
                        }
                    } else {
                        Text(provider.name.uppercased())
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                            .padding(.top, 10)
                            .padding(.bottom, 4)

                        ForEach(catalog, id: \.self) { modelId in
                            let label = model.modelLabel(providerId: provider.id, modelId: modelId)
                            modelMenuRow(
                                title: label,
                                selected: selectedProviderId == provider.id && selectedModelId == modelId
                            ) {
                                selectedProviderId = provider.id
                                selectedModelId = modelId
                                selectedEffort = ""
                                showModelMenu = false
                            }
                        }
                    }
                }
            }
        }
    }

    private func modelMenuRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.subheadline.weight(selected ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func send() {
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!prompt.isEmpty || !attachments.isEmpty), !thread.transcript.running, !isAwaitingAnswer else { return }
        let uploads = attachments.map {
            AttachmentUpload(
                name: $0.name,
                mediaType: $0.mediaType,
                data: $0.data.base64EncodedString()
            )
        }
        draft = ""
        attachments = []
        let providerId = selectedProviderId.isEmpty ? nil : selectedProviderId
        let modelId = selectedModelId.isEmpty ? nil : selectedModelId
        let effort = effortLevels.isEmpty ? nil : activeEffort
        Task {
            await thread.send(
                prompt,
                providerId: providerId,
                modelId: modelId,
                reasoningEffort: effort,
                attachments: uploads
            )
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            thread.errorMessage = error.localizedDescription
        case .success(let urls):
            for url in urls {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else {
                    thread.errorMessage = "Could not read \(url.lastPathComponent)"
                    continue
                }
                let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                appendAttachment(
                    name: url.lastPathComponent,
                    mediaType: type,
                    data: data,
                    thumbnail: type.hasPrefix("image/") ? UIImage(data: data) : nil
                )
            }
        }
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        for (index, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let type = item.supportedContentTypes.first?.preferredMIMEType ?? "image/jpeg"
            let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let name = "photo-\(attachments.count + index + 1).\(ext)"
            appendAttachment(
                name: name,
                mediaType: type,
                data: data,
                thumbnail: UIImage(data: data)
            )
        }
    }

    private func appendAttachment(name: String, mediaType: String, data: Data, thumbnail: UIImage?) {
        let maxCount = 10
        let maxTotalBytes = 10 * 1024 * 1024
        let maxImageBytes = 5 * 1024 * 1024

        if attachments.count >= maxCount {
            thread.errorMessage = "You can attach up to \(maxCount) files per message."
            return
        }
        if mediaType.hasPrefix("image/"), data.count > maxImageBytes {
            thread.errorMessage = "\(name) exceeds the 5 MB image limit."
            return
        }
        let currentBytes = attachments.reduce(0) { $0 + $1.data.count }
        if currentBytes + data.count > maxTotalBytes {
            thread.errorMessage = "Attachments in one message cannot exceed 10 MB."
            return
        }
        attachments.append(PendingAttachment(name: name, mediaType: mediaType, data: data, thumbnail: thumbnail))
    }
}

private struct PendingAttachment: Identifiable {
    let id = UUID()
    let name: String
    let mediaType: String
    let data: Data
    let thumbnail: UIImage?
}

private struct AskUserCard: View {
    let questions: [Question]
    let submitting: Bool
    let onSubmit: ([QuestionAnswer]) -> Void

    @State private var currentIndex = 0
    @State private var selections: [String: String] = [:]
    @State private var customText: [String: String] = [:]

    private var answers: [QuestionAnswer] {
        questions.compactMap { question in
            answer(for: question)
        }
    }

    private func answer(for question: Question) -> QuestionAnswer? {
        let custom = (customText[question.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            return QuestionAnswer(questionId: question.id, value: custom)
        }
        if let picked = selections[question.id], !picked.isEmpty {
            return QuestionAnswer(questionId: question.id, value: picked)
        }
        return nil
    }

    private var safeIndex: Int {
        min(max(currentIndex, 0), max(questions.count - 1, 0))
    }

    private var currentQuestion: Question? {
        guard !questions.isEmpty else { return nil }
        return questions[safeIndex]
    }

    private var allAnswered: Bool {
        !questions.isEmpty && answers.count == questions.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(.orange)
                Text(questions.count > 1 ? "Question \(safeIndex + 1) of \(questions.count)" : "Question from agent")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if questions.count > 1 {
                    HStack(spacing: 6) {
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                currentIndex = max(safeIndex - 1, 0)
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 26)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(safeIndex == 0)
                        .opacity(safeIndex == 0 ? 0.35 : 1)

                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                currentIndex = min(safeIndex + 1, questions.count - 1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .frame(width: 26, height: 26)
                                .background(Color.primary.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .disabled(safeIndex >= questions.count - 1)
                        .opacity(safeIndex >= questions.count - 1 ? 0.35 : 1)
                    }
                    .foregroundStyle(.primary)
                }
            }

            if let question = currentQuestion {
                VStack(alignment: .leading, spacing: 10) {
                    Text(question.text)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let choices = question.choices, !choices.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(choices, id: \.self) { choice in
                                let selected = selections[question.id] == choice.value
                                    && (customText[question.id] ?? "").isEmpty
                                Button {
                                    selections[question.id] = choice.value
                                    customText[question.id] = ""
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                            .font(.body)
                                            .foregroundStyle(selected ? Theme.foreground : .secondary.opacity(0.55))

                                        Text(choice.label)
                                            .font(.subheadline.weight(selected ? .medium : .regular))
                                            .foregroundStyle(selected ? Theme.foreground : .primary)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background {
                                        if selected {
                                            LinearGradient(
                                                colors: [Theme.userBubbleFrom, Theme.userBubbleTo],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        } else {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(Color.primary.opacity(0.06))
                                        }
                                    }
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(selected ? Color.white.opacity(0.28) : Color.clear, lineWidth: 1.25)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if question.choices == nil || question.choices?.isEmpty == true || question.allowCustom == true {
                        TextField(
                            "Write your answer…",
                            text: Binding(
                                get: { customText[question.id] ?? "" },
                                set: { customText[question.id] = $0 }
                            )
                        )
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                }
            }

            if let question = currentQuestion,
                safeIndex < questions.count - 1,
                !allAnswered
            {
                let nextDisabled = answer(for: question) == nil
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        currentIndex = min(safeIndex + 1, questions.count - 1)
                    }
                } label: {
                    actionButtonLabel(title: "Next", loading: false, disabled: nextDisabled)
                }
                .buttonStyle(.plain)
                .disabled(nextDisabled)
            } else {
                let submitDisabled = submitting || !allAnswered
                Button {
                    onSubmit(answers)
                } label: {
                    actionButtonLabel(title: "Submit answer", loading: submitting, disabled: submitDisabled)
                }
                .buttonStyle(.plain)
                .disabled(submitDisabled)
            }
        }
        .padding(14)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func actionButtonLabel(title: String, loading: Bool, disabled: Bool) -> some View {
        HStack {
            Spacer()
            if loading {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.foreground)
            } else {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
            }
            Spacer()
        }
        .padding(.vertical, 11)
        .background(
            LinearGradient(
                colors: [Theme.userBubbleFrom, Theme.userBubbleTo],
                startPoint: .leading,
                endPoint: .trailing
            ),
            in: Capsule()
        )
        .liquidGlassInteractive(in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.16), lineWidth: 1)
        )
        .opacity(disabled ? 0.45 : 1)
    }
}
