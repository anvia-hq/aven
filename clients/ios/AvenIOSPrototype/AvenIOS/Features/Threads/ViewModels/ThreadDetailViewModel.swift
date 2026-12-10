import Foundation
import Observation

/// Screen state for one thread: loads it, applies live events, and answers, declines or skips
/// what the agent waits on. The server confirms through events; this model never marks a
/// question answered on its own (PRD v0.2 §2: the server is the source of truth).
@MainActor
@Observable
final class ThreadDetailViewModel {
    enum ViewState: Equatable {
        case loading
        case loaded
        case error(AvenError)
    }

    private(set) var state: ViewState = .loading
    private(set) var session: SessionSummary
    private(set) var thread: SessionThread?

    var draft = ""
    var followUpDraft = ""
    var followUpModel: ThreadModelSelection? {
        didSet { if followUpModel != oldValue { messageError = nil } }
    }
    var photoDraft = ThreadPhotoDraft()
    var photoImportError: String?
    var photoImportID: UUID?
    private(set) var followUpModelCatalog: ThreadModelCatalogState = .loading
    private(set) var isSending = false
    private(set) var sendError: String?
    var messageError: AvenError?
    private var sendingDraftMessageID: String?
    /// The server said nothing is waiting (`409`): answered elsewhere, or the run moved on.
    /// Shown instead of the question until the reloaded thread says what is waiting.
    private(set) var answerNotice: String?
    /// The choice being sent, so its chip reads as selected while the request runs.
    private(set) var sendingChoice: String?
    /// The last answer that failed to send, for Try again.
    private(set) var failedResolution: InputResolution?
    /// Bumped by `retry()`; the view keys its load-and-observe task on it.
    private(set) var loadAttempt = 0
    /// The live stream dropped and is reattaching; cleared by the next snapshot.
    private(set) var isReconnecting = false
    /// Messages this screen sent while the agent works that are not settled yet, oldest first.
    private(set) var sentSteers: [SentSteer] = []
    /// The Stop request is on its way; the stream says when the run ended.
    private(set) var isStopping = false
    /// Earlier messages loaded on request, oldest first, above the live transcript.
    private(set) var earlierItems: [ThreadItem] = []
    /// Messages still before `earlierItems`; `nil` until a page is loaded (then the thread's
    /// own count applies).
    private(set) var earlierHidden: Int?
    private(set) var isLoadingEarlier = false
    private(set) var earlierError: String?

    struct SentSteer: Identifiable, Equatable {
        let id: String
        let text: String
        var photos: [ThreadPhoto] = []
        /// Why it was not delivered: the request failed or the server refused it.
        var failure: String?
    }

    // Shared with the composer extensions.
    let service: any AvenService
    private let home: ThreadListViewModel?
    private var connectionFailure: ThreadReadOnlyReason?

    init(session: SessionSummary, service: any AvenService, home: ThreadListViewModel? = nil) {
        self.session = session
        self.service = service
        self.home = home
    }

    // MARK: - Derived state

    /// What the agent waits on, while the server says it waits.
    var pendingInput: PendingInput? {
        guard state == .loaded, session.status == .needsInput, answerNotice == nil else { return nil }
        return thread?.pendingInput
    }

    /// The composer takes a typed answer only for a single question that allows one.
    var singleQuestion: InputQuestion? {
        guard let pendingInput, pendingInput.kind == .question, pendingInput.questions.count == 1 else { return nil }
        return pendingInput.questions[0]
    }

    var readOnlyReason: ThreadReadOnlyReason? {
        home?.readOnlyReason ?? connectionFailure ?? (isReconnecting ? .reconnecting : nil)
    }

    var canMutate: Bool { state == .loaded && readOnlyReason == nil }
    var canAnswer: Bool { pendingInput != nil && canMutate }
    var homeReadOnlyReason: ThreadReadOnlyReason? { home?.readOnlyReason }
    var workspaceScope: ThreadListScope? { home?.snapshotScope }

    /// How many earlier messages are not shown yet.
    var hiddenEarlier: Int { earlierHidden ?? thread?.hiddenCount ?? 0 }

    /// Earlier pages, then the live transcript.
    var allItems: [ThreadItem] { earlierItems + (thread?.items ?? []) }

    /// While the agent works, a typed message steers it (Aven decision 0098).
    var isSteering: Bool {
        state == .loaded && session.status == .running && pendingInput == nil
    }

    var canSend: Bool {
        guard canMutate, !isSending else { return false }
        if showsFollowUp || isSteering {
            let text = showsFollowUp ? followUpDraft : draft
            return !isImportingPhotos && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draftPhotos.isEmpty)
        }
        guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let singleQuestion, singleQuestion.acceptsFreeText else { return false }
        return true
    }

    /// Messages waiting for the agent: this screen's, then any another client sent.
    var steerBubbles: [SteerBubble] {
        let queued = thread?.queuedSteers ?? []
        let queuedIds = Set(queued.map(\.id))
        let mine = sentSteers.filter { $0.id != sendingDraftMessageID }.map { sent -> SteerBubble in
            let state: SteerBubble.State =
                if let failure = sent.failure { .failed(failure) } else if queuedIds.contains(sent.id) { .queued } else { .sending }
            return SteerBubble(id: sent.id, text: sent.text, state: state, photos: sent.photos.map(\.reference))
        }
        let sentIds = Set(sentSteers.map(\.id))
        let others = queued.filter { !sentIds.contains($0.id) }.map {
            SteerBubble(id: $0.id, text: $0.text, state: .queued, photos: $0.photos)
        }
        return mine + others
    }

    /// Ids of question items that already have a reply after them.
    var answeredQuestionIds: Set<String> {
        guard thread != nil else { return [] }
        let items = allItems
        var answered = Set<String>()
        var openQuestion: String?
        for item in items {
            switch item.kind {
            case .question: openQuestion = item.id
            case .userMessage, .meta:
                if let id = openQuestion { answered.insert(id) }
                openQuestion = nil
            default: break
            }
        }
        // The question the agent waits on now is not answered, whatever follows it.
        if pendingInput != nil, let last = items.last(where: { if case .question = $0.kind { true } else { false } }) {
            answered.remove(last.id)
        }
        return answered
    }

    // MARK: - Intents

    func load() async {
        if thread == nil { state = .loading }
        do {
            let loaded = try await service.thread(for: session.id)
            guard !Task.isCancelled else { return }
            thread = loaded
            state = .loaded
            connectionFailure = loaded.environment.isHostOnline ? nil : .offline
            if loaded.pendingInput != nil { answerNotice = nil }
        } catch is CancellationError {
            // View went away mid-load.
        } catch let error as AvenError {
            if !reportConnectionFailure(error) || thread == nil { state = .error(error) }
        } catch {
            state = .error(.unknown)
        }
    }

    func retry() {
        loadAttempt += 1
    }

    /// Applies this session's live events until the stream ends or the task is cancelled.
    func observeEvents() async {
        guard state == .loaded else { return }
        for await event in service.threadEvents(for: session.id) {
            guard !Task.isCancelled else { return }
            apply(event)
        }
        guard !Task.isCancelled, home != nil else { return }
        do {
            _ = try await service.currentHost()
        } catch let error as AvenError where !Task.isCancelled {
            reportConnectionFailure(error)
        } catch {}
    }

    func apply(_ event: AgentEvent) {
        guard event.sessionId == session.id else { return }
        switch event.kind {
        case .connectionChanged(let connection):
            isReconnecting = connection == .reconnecting
            return
        case .threadSynced(let sync):
            isReconnecting = false
            connectionFailure = nil
            // A new snapshot whose window moved replaces everything, the earlier pages too.
            if let hidden = sync.hiddenCount, hidden != thread?.hiddenCount {
                earlierItems = []
                earlierHidden = nil
            }
            if sync.pendingInput != nil { answerNotice = nil }
        case .inputResolved:
            answerNotice = nil
        case .runCompleted, .runFailed:
            answerNotice = nil
            isStopping = false
        case .steerResolved(let id, let outcome):
            switch outcome {
            case .applied: sentSteers.removeAll { $0.id == id }
            case .rejected(let reason):
                if let index = sentSteers.firstIndex(where: { $0.id == id }) {
                    sentSteers[index].failure = reason ?? "The agent didn't take this message."
                }
            }
        default:
            break
        }
        let previousStatus = session.status
        session = SessionEventReducer.apply(event, to: [session]).first ?? session
        if session.status != previousStatus {
            home?.observeOpenThread(session)
        }
        if let thread {
            self.thread = ThreadEventReducer.apply(event, to: thread)
        }
    }

    /// Sends the draft for the current action: steering, follow-up, or a typed answer.
    func send() async {
        guard canSend else { return }
        if isSteering, draftPhotos.isEmpty {
            await steer()
            return
        }
        if showsFollowUp || isSteering {
            await sendDraftMessage(steering: isSteering)
            return
        }
        guard let question = singleQuestion else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = question.choices.first { $0.label.caseInsensitiveCompare(text) == .orderedSame }?.value ?? text
        if await resolve(.answers([InputAnswer(questionId: question.id, value: value)], secretScope: .project)) {
            draft = ""
        }
    }

    /// Answers the single question with one of its choices.
    func choose(_ choice: InputQuestion.Choice) async {
        guard canAnswer, let question = singleQuestion, !isSending else { return }
        sendingChoice = choice.value
        defer { sendingChoice = nil }
        await resolve(.answers([InputAnswer(questionId: question.id, value: choice.value)], secretScope: .project))
    }

    /// Sends the answer that just failed again.
    func retryFailedAnswer() async {
        guard canAnswer, let failedResolution else { return }
        if case .answers(let answers, _) = failedResolution, answers.count == 1 {
            sendingChoice = answers[0].value
        }
        defer { sendingChoice = nil }
        await resolve(failedResolution)
    }

    /// Answers several questions, or a secret request, from a sheet.
    @discardableResult
    func submit(_ answers: [InputAnswer], secretScope: SecretScope = .project) async -> Bool {
        await resolve(.answers(answers, secretScope: secretScope))
    }

    @discardableResult
    func decline() async -> Bool {
        guard pendingInput?.kind == .question else { return false }
        return await resolve(.decline)
    }

    @discardableResult
    func skipSecrets() async -> Bool {
        guard let pendingInput, pendingInput.kind == .secret else { return false }
        return await resolve(.skipSecrets(questionIds: pendingInput.questions.map(\.id)))
    }

    /// The server confirms through events; until then nothing is marked answered here.
    @discardableResult
    private func resolve(_ resolution: InputResolution) async -> Bool {
        guard canAnswer, !isSending else { return false }
        isSending = true
        sendError = nil
        failedResolution = nil
        defer { isSending = false }
        do {
            try await service.resolveInput(sessionId: session.id, resolution)
            return true
        } catch let error as AvenError where error.code == AvenError.notWaitingForInput.code {
            // Not a failure to retry: someone answered, or the run moved on. Reload the truth.
            answerNotice = "This was already answered, or the agent stopped waiting."
            draft = ""
            await load()
        } catch let error as AvenError {
            reportConnectionFailure(error)
            sendError = error.message
            if error.recoverable { failedResolution = resolution }
        } catch {
            sendError = AvenError.unknown.message
            failedResolution = resolution
        }
        return false
    }

    /// Loads the up to 100 messages before the ones shown (decision 0168).
    func loadEarlier() async {
        let before = hiddenEarlier
        guard before > 0, !isLoadingEarlier else { return }
        isLoadingEarlier = true
        earlierError = nil
        defer { isLoadingEarlier = false }
        do {
            let page = try await service.earlierMessages(sessionId: session.id, before: before)
            // Another page or a new snapshot came first: this one no longer fits.
            guard before == hiddenEarlier else { return }
            earlierItems = page.items + earlierItems
            earlierHidden = page.hidden
        } catch is CancellationError {
        } catch {
            if let error = error as? AvenError { reportConnectionFailure(error) }
            earlierError = (error as? AvenError)?.message ?? AvenError.unknown.message
        }
    }

    /// An image or video the agent showed in this thread.
    nonisolated func artifact(_ name: String) async throws -> Data {
        try await service.artifact(name, sessionId: session.id)
    }

    // MARK: - Steering and Stop

    /// Shows the message at once, clears the field, and sends it (as the web does). It stays
    /// "sending" until the server lists it as queued, and leaves when the agent takes it.
    private func steer() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSteering, !text.isEmpty else { return }
        draft = ""
        await deliver(text)
    }

    /// Sends a message that was not delivered again, as a new message.
    func resendSteer(_ id: String) async {
        guard canMutate, let sent = sentSteers.first(where: { $0.id == id }) else { return }
        sentSteers.removeAll { $0.id == id }
        await deliver(sent.text, photos: sent.photos)
    }

    func discardSteer(_ id: String) {
        sentSteers.removeAll { $0.id == id }
    }

    private func deliver(_ text: String, photos: [ThreadPhoto] = []) async {
        let id = "ios-" + UUID().uuidString.lowercased()
        sentSteers.append(SentSteer(id: id, text: text, photos: photos))
        do {
            let steered =
                try await photos.isEmpty
                ? service.send(text, steerId: id, sessionId: session.id)
                : service.sendPhotoMessage(text, photos: photos, steerId: id, sessionId: session.id, model: nil)
            // Not steered: the run had ended, so the message started a new one and the
            // transcript shows it as the person's message.
            if !steered { sentSteers.removeAll { $0.id == id } }
        } catch {
            if let error = error as? AvenError { reportConnectionFailure(error) }
            let reason = (error as? AvenError)?.message ?? AvenError.unknown.message
            if let index = sentSteers.firstIndex(where: { $0.id == id }) { sentSteers[index].failure = reason }
        }
    }

    /// Asks the server to stop the run; the stream confirms it ended (PRD principle 2).
    func stop() async {
        guard canMutate, session.status == .running, !isStopping else { return }
        isStopping = true
        sendError = nil
        do {
            try await service.stopRun(sessionId: session.id)
        } catch {
            isStopping = false
            let error = (error as? AvenError) ?? .unknown
            if !reportConnectionFailure(error) { sendError = error.message }
        }
    }

    @discardableResult
    private func reportConnectionFailure(_ error: AvenError) -> Bool {
        guard let reason = ThreadReadOnlyReason(error: error) else { return false }
        connectionFailure = reason
        home?.reportConnectionFailure(error)
        return true
    }
}

extension ThreadDetailViewModel {
    var showsFollowUp: Bool {
        state == .loaded && session.status == .idle && session.isCreatedByViewer
    }

    var canChooseFollowUpModel: Bool { showsFollowUp && canMutate && !isSending }

    func loadFollowUpModels() async {
        guard canChooseFollowUpModel else { return }
        followUpModelCatalog = .loading
        do {
            let providers = try await service.modelCatalog()
            guard !Task.isCancelled else { return }
            followUpModelCatalog = .ready(providers.filter { !$0.models.isEmpty })
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            let error = (error as? AvenError) ?? .unknown
            reportConnectionFailure(error)
            followUpModelCatalog = .failed(error)
        }
    }

    func resetComposerContext() {
        followUpModel = nil
        followUpModelCatalog = .loading
        discardPhotoDraft()
    }

    private func sendDraftMessage(steering: Bool) async {
        let text = (steering ? draft : followUpDraft).trimmingCharacters(in: .whitespacesAndNewlines)
        let photos = draftPhotos
        let id = "ios-" + UUID().uuidString.lowercased()
        messageError = nil
        photoImportError = nil
        isSending = true
        sendingDraftMessageID = id
        // A run can start on another client before the request arrives. Register the ID now
        // so an early steer event can settle it. The composer shows progress until the reply.
        sentSteers.append(SentSteer(id: id, text: text, photos: photos))
        defer {
            sendingDraftMessageID = nil
            isSending = false
        }
        do {
            let steered =
                try await photos.isEmpty
                ? service.sendRunMessage(text, steerId: id, sessionId: session.id, model: followUpModel)
                : service.sendPhotoMessage(text, photos: photos, steerId: id, sessionId: session.id, model: steering ? nil : followUpModel)
            if !steered { discardSteer(id) }
            if steering { draft = "" } else { followUpDraft = "" }
            photoDraft = ThreadPhotoDraft()
        } catch {
            discardSteer(id)
            let error = (error as? AvenError) ?? .unknown
            if !reportConnectionFailure(error) { messageError = error }
        }
    }

    func discardPhotoDraft() {
        photoImportID = nil
        photoImportError = nil
        messageError = nil
        photoDraft = ThreadPhotoDraft()
        sentSteers.removeAll { !$0.photos.isEmpty }
    }
}

/// A message sent while the agent works, as the thread shows it under the transcript.
struct SteerBubble: Identifiable, Equatable {
    enum State: Equatable {
        case sending
        /// The server has it; the agent reads it at its next step.
        case queued
        /// Not delivered, with why.
        case failed(String)
    }

    let id: String
    let text: String
    let state: State
    var photos: [ThreadPhotoReference] = []
}
