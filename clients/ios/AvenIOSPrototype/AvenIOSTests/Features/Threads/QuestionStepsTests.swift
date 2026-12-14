import Testing

@testable import AvenIOS

@Suite("QuestionSteps")
struct QuestionStepsTests {
    private let store = InputQuestion(
        id: "store", text: "Where?", choices: [.init(label: "In memory", value: "memory"), .init(label: "Redis", value: "redis")],
        allowsCustom: false)
    private let ttl = InputQuestion(id: "ttl", text: "How long?")
    private let scope = InputQuestion(
        id: "scope", text: "Who?", choices: [.init(label: "Per user", value: "user"), .init(label: "Everyone", value: "all")])

    @Test func choosingMovesOnAndTheLastStepIsAReview() {
        var steps = QuestionSteps(questions: [store, ttl, scope])
        #expect(steps.progressLabel == "Question 1 of 3")
        #expect(!steps.isCurrentAnswered)

        steps.choose(store.choices[1])
        #expect(steps.current == ttl)
        #expect(!steps.canSend)

        steps.next()
        #expect(steps.current == ttl, "Next waits for an answer")
        steps.write("  10 minutes ")
        steps.next()
        steps.choose(scope.choices[0])

        #expect(steps.isReviewing)
        #expect(steps.progressLabel == "Review your answers")
        #expect(steps.canSend)
        #expect(steps.shownAnswer(for: store) == "Redis")
        #expect(
            steps.answers == [
                InputAnswer(questionId: "store", value: "redis"),
                InputAnswer(questionId: "ttl", value: "10 minutes"),
                InputAnswer(questionId: "scope", value: "user"),
            ])
    }

    @Test func aTypedAnswerReplacesTheChoice() {
        var steps = QuestionSteps(questions: [scope, ttl])
        steps.choose(scope.choices[1])
        steps.edit(scope)
        #expect(steps.selectedChoice(for: scope) == "all")

        steps.write("Per team")
        #expect(steps.selectedChoice(for: scope) == nil)
        #expect(steps.value(for: scope) == "Per team")
    }

    @Test func backAndEditKeepTheAnswers() {
        var steps = QuestionSteps(questions: [store, ttl])
        steps.choose(store.choices[0])
        steps.write("1h")
        steps.next()
        #expect(steps.isReviewing)

        steps.edit(store)
        #expect(steps.current == store)
        #expect(steps.selectedChoice(for: store) == "memory")
        steps.back()
        #expect(steps.step == 0, "Back stops at the first question")
    }

    @Test func oneQuestionHasNoReview() {
        var steps = QuestionSteps(questions: [ttl])
        #expect(!steps.hasReview)
        #expect(!steps.canSend)
        steps.write("A minute")
        steps.next()
        #expect(steps.step == 0)
        #expect(steps.canSend)
    }
}
