import Foundation

/// What the agent is waiting on (PRD v0.2 §5.3): a question (Aven `ask_user`) or a secret
/// (Aven `request_secret`). Both are answered with one value per question.
struct PendingInput: Sendable, Hashable {
    enum Kind: String, Sendable, Hashable {
        /// `ask_user`: pick a choice or write an answer. Can be declined.
        case question
        /// `request_secret`: masked values, stored as variables. Can be skipped, not declined.
        case secret
    }

    var kind: Kind
    var questions: [InputQuestion]

    /// One line for banners and lists.
    var summary: String {
        switch kind {
        case .question:
            return questions.count == 1 ? questions[0].text : "\(questions[0].text) (+\(questions.count - 1) more)"
        case .secret:
            // The kind already says it is a secret; the names say which.
            return questions.map(\.id).joined(separator: ", ")
        }
    }
}

struct InputQuestion: Identifiable, Sendable, Hashable {
    struct Choice: Sendable, Hashable {
        var label: String
        var value: String
    }

    /// For a secret, the variable name the value is stored as (e.g. `STRIPE_KEY`).
    let id: String
    var text: String
    var choices: [Choice] = []
    /// A free answer is allowed besides the choices. Always true without choices.
    var allowsCustom: Bool = true

    var acceptsFreeText: Bool { choices.isEmpty || allowsCustom }
}

struct InputAnswer: Sendable, Hashable {
    var questionId: String
    var value: String
}

/// Where Aven keeps an answered secret.
enum SecretScope: String, Sendable, Hashable, CaseIterable {
    case project
    case personal
}

/// How the person resolves what the agent waits on.
enum InputResolution: Sendable, Hashable {
    case answers([InputAnswer], secretScope: SecretScope)
    /// Declines a question and stops the run (`POST /threads/:id/decline`).
    case decline
    /// Leaves a secret unset; the agent continues without it (`skipSecrets`).
    case skipSecrets(questionIds: [String])
}
