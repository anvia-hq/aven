import Testing

@testable import AvenIOS

struct SecretDraftTests {
    @Test func requiresEveryFieldAndBuildsAnswersInRequestOrder() {
        let questions = [InputQuestion(id: "second", text: "Second"), InputQuestion(id: "first", text: "First")]
        var draft = SecretDraft(values: ["first": "  sample value  ", "second": "\n "])
        #expect(draft.answers(for: questions) == nil)

        draft.values["second"] = " example\n"
        #expect(
            draft.answers(for: questions) == [
                InputAnswer(questionId: "second", value: "example"),
                InputAnswer(questionId: "first", value: "sample value"),
            ])
    }
}
