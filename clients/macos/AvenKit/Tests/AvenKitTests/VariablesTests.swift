import Testing

@testable import AvenKit

@Suite struct VariablesTests {
    @Test func parsesEnvLinesQuotesAndComments() {
        let parsed = VariableRules.parseEnv(
            """
            # comment
            export TOKEN=abc123
            NAME="hello world" # trailing
            SINGLE='a\\nb'
            EMPTY=
            bad line
            """)
        #expect(parsed.entries == [
            ParsedEntry(name: "TOKEN", value: "abc123"),
            ParsedEntry(name: "NAME", value: "hello world"),
            ParsedEntry(name: "SINGLE", value: "a\\nb"),
            ParsedEntry(name: "EMPTY", value: ""),
        ])
        #expect(parsed.issues.map(\.line) == [6])
    }

    @Test func laterDuplicateWinsAndMultilineQuotesJoin() {
        let parsed = VariableRules.parseEnv("A=1\nKEY=\"line1\nline2\"\nA=2")
        #expect(parsed.entries == [ParsedEntry(name: "KEY", value: "line1\nline2"), ParsedEntry(name: "A", value: "2")])
    }

    @Test func looksLikeEnvOnlyForAssignments() {
        #expect(VariableRules.looksLikeEnv("A=1"))
        #expect(VariableRules.looksLikeEnv("A=1\nB=2"))
        #expect(!VariableRules.looksLikeEnv("just text"))
    }

    @Test func problemsMatchTheWeb() {
        #expect(VariableRules.problem(name: "", value: "x", others: []) == nil)
        #expect(VariableRules.problem(name: "1BAD", value: "", others: []) == .name)
        #expect(VariableRules.problem(name: "aven_token", value: "", others: []) == .reserved)
        #expect(VariableRules.problem(name: "A", value: "", others: ["A"]) == .duplicate)
        #expect(VariableRules.problem(name: "A", value: "", others: []) == nil)
    }

    @Test func secretsShowOnlyTheHint() {
        let secret = Variable(name: "K", secret: true, value: nil, valueHint: "wxyz", updatedAt: "")
        #expect(secret.shown == "••••••wxyz")
    }
}
