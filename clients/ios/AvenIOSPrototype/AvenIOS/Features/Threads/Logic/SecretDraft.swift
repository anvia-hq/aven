import Foundation

struct SecretDraft {
    var values: [String: String] = [:]

    func answers(for questions: [InputQuestion]) -> [InputAnswer]? {
        let answers = questions.map {
            InputAnswer(questionId: $0.id, value: (values[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return answers.allSatisfy { !$0.value.isEmpty } ? answers : nil
    }
}
