import Foundation

/// Walks the person through the agent's questions one at a time, as Aven's web `question-form`
/// does: a choice or a typed answer per question, Next and Back, and, with more than one
/// question, a review step before sending. A typed answer wins over a choice, as on the web
/// (`valueOf`). Pure, so the sheet and tests share it.
struct QuestionSteps: Equatable {
    struct Draft: Equatable {
        var choice = ""
        var custom = ""

        var value: String {
            let typed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
            return typed.isEmpty ? choice : typed
        }
    }

    let questions: [InputQuestion]
    private(set) var drafts: [String: Draft] = [:]
    /// Index of the question on screen; `questions.count` is the review step.
    private(set) var step = 0

    init(questions: [InputQuestion]) {
        self.questions = questions
    }

    /// The review step exists only for more than one question.
    var hasReview: Bool { questions.count > 1 }

    var isReviewing: Bool { hasReview && step == questions.count }

    var current: InputQuestion? { questions.indices.contains(step) ? questions[step] : nil }

    var isLastQuestion: Bool { step == questions.count - 1 }

    /// "Question 2 of 3", or "Review" on the review step.
    var progressLabel: String {
        isReviewing ? "Review your answers" : "Question \(step + 1) of \(questions.count)"
    }

    func draft(for question: InputQuestion) -> Draft { drafts[question.id] ?? Draft() }

    func value(for question: InputQuestion) -> String { draft(for: question).value }

    /// The chosen choice, when the answer is a choice and not typed.
    func selectedChoice(for question: InputQuestion) -> String? {
        let draft = draft(for: question)
        guard draft.custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !draft.choice.isEmpty else { return nil }
        return draft.choice
    }

    /// What the review step shows: a choice's label, or the typed text.
    func shownAnswer(for question: InputQuestion) -> String {
        let value = value(for: question)
        return question.choices.first { $0.value == value }?.label ?? value
    }

    var isCurrentAnswered: Bool { current.map { !value(for: $0).isEmpty } ?? true }

    var isComplete: Bool { questions.allSatisfy { !value(for: $0).isEmpty } }

    /// Send is offered on the last question (one question) or on the review step.
    var canSend: Bool { (isReviewing || (!hasReview && isLastQuestion)) && isComplete }

    var answers: [InputAnswer] { questions.map { InputAnswer(questionId: $0.id, value: value(for: $0)) } }

    // MARK: - Changes

    /// Picks a choice, clears a typed answer, and moves on, as the web form does.
    mutating func choose(_ choice: InputQuestion.Choice) {
        guard let question = current else { return }
        drafts[question.id] = Draft(choice: choice.value, custom: "")
        if hasReview { step += 1 }
    }

    mutating func write(_ text: String) {
        guard let question = current else { return }
        drafts[question.id] = Draft(choice: "", custom: text)
    }

    mutating func next() {
        guard isCurrentAnswered, step < (hasReview ? questions.count : questions.count - 1) else { return }
        step += 1
    }

    mutating func back() {
        guard step > 0 else { return }
        step -= 1
    }

    /// From the review step, back to one question to change its answer.
    mutating func edit(_ question: InputQuestion) {
        guard let index = questions.firstIndex(of: question) else { return }
        step = index
    }
}
