import Foundation
import Testing

@testable import AvenIOS

@Suite("Composer suggestions")
struct ComposerSuggestionStateTests {
    @Test func replacesTheTokenAtTheCaretWithoutLosingTheSuffix() throws {
        let prefix = "🙂 Review @doc"
        let draft = prefix + "zzz and keep this"
        let cursor = NSRange(location: prefix.utf16.count, length: 0)
        let trigger = try #require(ComposerSuggestionState.trigger(in: draft, selection: cursor))
        #expect(trigger.query.text == "doc")
        let token = "@docs/Résumé – 日本語.md"
        let result = try #require(trigger.inserting(token, into: draft))
        #expect(result.text == "🙂 Review \(token) and keep this")
        #expect(result.cursor.location == "🙂 Review \(token) ".utf16.count)
    }

    @Test func recomputesAfterEditingAndIgnoresNonCaretSelections() throws {
        let root = try #require(ComposerSuggestionState.trigger(in: "@", selection: NSRange(location: 1, length: 0)))
        let folder = try #require(root.inserting("@docs/", into: "@", continuesQuery: true))
        #expect(ComposerSuggestionState.trigger(in: folder.text, selection: folder.cursor)?.query.text == "docs/")
        let edited = "@日本"
        #expect(
            ComposerSuggestionState.trigger(in: edited, selection: NSRange(location: edited.utf16.count, length: 0))?.query.text == "日本")
        #expect(ComposerSuggestionState.trigger(in: "plain", selection: NSRange(location: 5, length: 0)) == nil)
        #expect(ComposerSuggestionState.trigger(in: "x@y", selection: NSRange(location: 3, length: 0)) == nil)
        #expect(ComposerSuggestionState.trigger(in: "@file", selection: NSRange(location: 1, length: 2)) == nil)
    }
}

extension ComposerSuggestionStateTests {
    @Test func replacesASkillTokenAtTheCaret() throws {
        let prefix = "📝 Try /rev"
        let draft = prefix + "zzz and keep this"
        let cursor = NSRange(location: prefix.utf16.count, length: 0)
        let trigger = try #require(ComposerSuggestionState.trigger(in: draft, selection: cursor))
        #expect(trigger.query == .init(kind: .skill, text: "rev"))
        let result = try #require(trigger.inserting("/review-changes", into: draft))
        #expect(result.text == "📝 Try /review-changes and keep this")
        #expect(result.cursor.location == "📝 Try /review-changes ".utf16.count)
        #expect(ComposerSuggestionState.trigger(in: result.text, selection: result.cursor) == nil)
        #expect(ComposerSuggestionState.trigger(in: "https://", selection: NSRange(location: 8, length: 0)) == nil)
    }

    @Test func keepsTheFirstSkillByNameInCatalogOrder() {
        let ready = MockComposerSkills.available(workspaceReady: true)
        let results = ComposerSuggestion.matchingSkills(ready, query: "")
        #expect(results.map(\.name) == ["review-changes", "release-notes", "summarize"])
        #expect(results.map(\.source) == [.repository, .personal, .builtIn])
        #expect(ComposerSuggestion.matchingSkills(ready, query: "REVIEW").map(\.source) == [.repository])
        let fallback = MockComposerSkills.available(workspaceReady: false)
        #expect(ComposerSuggestion.matchingSkills(fallback, query: "").map(\.source) == [.personal, .personal, .builtIn])
        #expect(ComposerSuggestion.matchingSkills(fallback, query: "review").map(\.source) == [.personal])
        #expect(ComposerSuggestion.matchingSkills(fallback, query: "summar").map(\.source) == [.builtIn])
        #expect(ComposerSuggestion.matchingSkills(ready, query: "missing").isEmpty)
    }
}
