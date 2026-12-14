struct MockModelCatalog: Sendable {
    enum Scenario: String, Sendable {
        case standard
        case empty
        case failOnce
    }

    var scenario: Scenario = .standard
    var failsNextFirstMessage = false

    static let defaultModel = ThreadModelProvider.Model(
        id: "sonnet", name: "Sonnet 5.5", efforts: ["low", "medium", "high"], defaultEffort: "medium")

    static let providers: [ThreadModelProvider] = [
        .init(
            id: "anthropic", name: "Anthropic",
            models: [
                defaultModel,
                .init(id: "haiku", name: "Haiku 4.5", efforts: ["low", "medium"], defaultEffort: "low"),
            ]),
        .init(
            id: "openai", name: "OpenAI",
            models: [.init(id: "codex", name: "GPT-5 Codex with extended context for repository analysis")]),
    ]
}

extension MockAvenService {
    func modelCatalog() async throws -> [ThreadModelProvider] {
        _ = try await runners()
        switch modelFixtures.scenario {
        case .standard: return MockModelCatalog.providers
        case .empty: return []
        case .failOnce:
            modelFixtures.scenario = .standard
            throw AvenError(code: "mock_catalog", message: "The model catalog didn’t load.", recoverable: true)
        }
    }

    func sendRunMessage(_ text: String, steerId: String, sessionId: String, model: ThreadModelSelection?) async throws -> Bool {
        if modelFixtures.failsNextFirstMessage {
            try failFirstMessageIfRequested(try await reachableSession(sessionId))
        }
        let steered = try await send(text, steerId: steerId, sessionId: sessionId)
        if !steered { confirmRunModel(model, sessionId: sessionId) }
        return steered
    }

    func failFirstMessageIfRequested(_ session: SessionSummary) throws {
        guard modelFixtures.failsNextFirstMessage, session.status == .notStarted else { return }
        modelFixtures.failsNextFirstMessage = false
        throw AvenError(code: "mock_first_message", message: "The first message didn’t send.", recoverable: true)
    }

    func confirmRunModel(_ model: ThreadModelSelection?, sessionId: String) {
        let confirmedModel = model?.model ?? MockModelCatalog.defaultModel
        let effort = model == nil ? confirmedModel.defaultEffort : model?.resolvedEffort
        commit(sessionId, modelLabel: confirmedModel.name) {
            $0.modelName = confirmedModel.name
            $0.reasoningEffort = effort
        }
    }
}
