import Foundation
import Observation

/// New thread (PRD v0.2 F-40), as the web starts one: pick a project (and a runner when there
/// is a choice), write what the agent should do, then `POST /threads` and send the prompt as the
/// first message. If the thread is made but the message does not go, the sheet keeps the draft
/// and the thread, and Start sends to that thread again instead of making another.
@MainActor
@Observable
final class NewThreadViewModel {
    enum Phase: Equatable {
        case loading
        case ready
        case failed(String)
    }

    private(set) var phase: Phase = .loading
    private(set) var projects: [ProjectRef] = []
    /// Online runners, to pick one other than the project's.
    private(set) var runners: [Runner] = []
    var search = ""
    var selectedProjectId: String?
    /// `nil` runs on the project's own runner.
    var selectedRunnerId: String?
    var prompt = ""
    var selectedModel: ThreadModelSelection?
    private(set) var modelCatalog: ThreadModelCatalogState = .loading
    private(set) var isStarting = false
    private(set) var error: String?
    /// Made, but its first message did not go yet.
    private(set) var created: SessionSummary?
    private(set) var workspaceReady = false
    private(set) var photoDraft = ThreadPhotoDraft()
    private(set) var photoImportError: String?
    private(set) var isImportingPhotos = false

    private let service: any AvenService
    private let home: ThreadListViewModel?

    init(service: any AvenService, home: ThreadListViewModel? = nil) {
        self.service = service
        self.home = home
    }

    // MARK: - Derived state

    var visibleProjects: [ProjectRef] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return projects }
        return projects.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var selectedProject: ProjectRef? { projects.first { $0.id == selectedProjectId } }

    /// The runner a thread in the chosen project gets unless another is picked.
    var projectRunner: Runner? { runners.first { $0.id == selectedProject?.runnerId } }

    var showsRunnerPicker: Bool { runners.count > 1 && created == nil }

    /// The project and runner are fixed once the thread exists.
    var canChangeTarget: Bool { created == nil && !isStarting }

    private var trimmedPrompt: String { prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    var readOnlyReason: ThreadReadOnlyReason? { home?.readOnlyReason }

    var supportsPhotos: Bool { service.supportsPhotoMessages }
    var supportsSuggestions: Bool { service.supportsComposerSuggestions }
    var hasDraft: Bool { !prompt.isEmpty || !photoDraft.photos.isEmpty || selectedModel != nil || created != nil }

    var canStart: Bool {
        (created != nil || selectedProject != nil) && (!trimmedPrompt.isEmpty || !photoDraft.photos.isEmpty)
            && !isStarting && !isImportingPhotos && (home?.canCreateSession ?? true)
    }

    func discardDraft() {
        guard !isStarting, !isImportingPhotos else { return }
        prompt = ""
        photoDraft = ThreadPhotoDraft()
        selectedModel = nil
        selectedProjectId = nil
        selectedRunnerId = nil
        created = nil
        workspaceReady = false
        error = nil
        photoImportError = nil
    }

    func searchSuggestions(_ query: ComposerSuggestionState.Query) async throws -> ComposerSuggestionResults {
        switch query.kind {
        case .skill:
            let skills = try await service.composerSkills(sessionId: workspaceReady ? created?.id : nil)
            return .available(ComposerSuggestion.matchingSkills(skills, query: query.text).map(ComposerSuggestion.skill))
        case .file:
            guard workspaceReady, let created else { return .unavailable }
            switch try await service.searchThreadFiles(sessionId: created.id, query: query.text) {
            case .available(let files): return .available(files.map(ComposerSuggestion.file))
            case .runnerUnavailable: return .unavailable
            }
        }
    }

    /// The thread's title, from the prompt, as the web makes it.
    static func title(for prompt: String) -> String {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "New thread" }
        return text.count > 50 ? String(text.prefix(47)) + "..." : text
    }

    // MARK: - Intents

    func load() async {
        phase = .loading
        do {
            async let projectsRequest = service.projects()
            async let runnersRequest = service.runners()
            projects = try await projectsRequest
            runners = ((try? await runnersRequest) ?? []).filter(\.isOnline)
            if projects.count == 1 { selectedProjectId = projects[0].id }
            phase = .ready
        } catch {
            if let error = error as? AvenError { home?.reportConnectionFailure(error) }
            phase = .failed((error as? AvenError)?.message ?? AvenError.unknown.message)
        }
    }

    func loadModelCatalog() async {
        modelCatalog = .loading
        do {
            let providers = try await service.modelCatalog()
            guard !Task.isCancelled else { return }
            modelCatalog = .ready(providers.filter { !$0.models.isEmpty })
        } catch is CancellationError {
            // Closing the picker cancels its load. A new presentation can start it again.
        } catch {
            guard !Task.isCancelled else { return }
            let error = (error as? AvenError) ?? .unknown
            home?.reportConnectionFailure(error)
            modelCatalog = .failed(error)
        }
    }

    /// Makes the thread (once) and sends its first message. Returns the thread when the agent
    /// was asked to start; the sheet then opens it.
    func start() async -> SessionSummary? {
        guard canStart else { return nil }
        isStarting = true
        error = nil
        let model = selectedModel
        let text = trimmedPrompt
        let photos = photoDraft.photos
        let messageID = "ios-" + UUID().uuidString.lowercased()
        defer { isStarting = false }

        let thread: SessionSummary
        if let created {
            thread = created
        } else {
            guard let project = selectedProject else { return nil }
            do {
                thread = try await service.createThread(
                    projectId: project.id, runnerId: selectedRunnerId, title: Self.title(for: text))
                created = thread
            } catch {
                if let error = error as? AvenError { home?.reportConnectionFailure(error) }
                self.error = "Couldn't create the thread. \((error as? AvenError)?.message ?? AvenError.unknown.message)"
                return nil
            }
        }

        guard home?.canCreateSession ?? true else { return nil }
        do {
            if photos.isEmpty {
                _ = try await service.sendRunMessage(text, steerId: messageID, sessionId: thread.id, model: model)
            } else {
                _ = try await service.sendPhotoMessage(text, photos: photos, steerId: messageID, sessionId: thread.id, model: model)
            }
            photoDraft = ThreadPhotoDraft()
            return thread
        } catch {
            if let error = error as? AvenError { home?.reportConnectionFailure(error) }
            let reason = (error as? AvenError)?.message ?? AvenError.unknown.message
            if supportsSuggestions, case .available? = try? await service.searchThreadFiles(sessionId: thread.id, query: "") {
                workspaceReady = true
            } else {
                workspaceReady = false
            }
            self.error = "The thread was created, but the agent didn't start. \(reason) Tap Start to try again."
            return nil
        }
    }
}

extension NewThreadViewModel: ComposerPhotoEditing {
    var canEditPhotos: Bool { supportsPhotos && !isStarting && !isImportingPhotos && readOnlyReason == nil }

    func canOpenPhotoPicker() -> Bool {
        guard canEditPhotos else { return false }
        if photoDraft.remainingCount > 0 { return true }
        photoImportError = AvenError.photoCountLimit.message
        return false
    }

    func importPhotos(count: Int, load: (Int) async throws -> ThreadPhoto) async {
        guard count > 0, canOpenPhotoPicker() else { return }
        isImportingPhotos = true
        photoImportError = nil
        defer { isImportingPhotos = false }
        do {
            let staged = try await photoDraft.adding(count: count, load: load)
            try Task.checkCancellation()
            guard readOnlyReason == nil else { return }
            photoDraft = staged
        } catch is CancellationError {
        } catch {
            photoImportError = (error as? AvenError)?.message ?? AvenError.photoUnreadable.message
        }
    }

    func removePhoto(_ id: UUID) {
        guard canEditPhotos else { return }
        photoDraft.remove(id)
        photoImportError = nil
    }
}
