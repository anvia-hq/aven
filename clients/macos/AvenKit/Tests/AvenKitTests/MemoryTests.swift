import Foundation
import Testing
@testable import AvenKit

@Suite struct MemoryTests {
    @Test func sectionsGroupNotesAndKeepOtherWorkspaceProjectFallback() throws {
        let projects = [
            Project(id: "p1", name: "Aven", repoFullName: "anvia-hq/aven"),
        ]
        let botData = Data(#"[{"id":"b1","name":"Alice","handle":"alice","instruction":"","description":"","avatar":"🤖","hasComputer":false,"isMain":true,"createdAt":"2026-12-03T00:00:00Z","updatedAt":"2026-12-03T00:00:00Z"}]"#.utf8)
        let bots = try JSONDecoder().decode([Bot].self, from: botData)
        let notes = [
            MemoryNote(
                id: "n1",
                scope: .personal,
                name: "prefers-small-commits.md",
                description: "Keep commits atomic",
                body: "---\ndescription: Keep commits atomic\ntype: user\n---\n",
                updatedAt: "2026-12-03T00:00:00Z"
            ),
            MemoryNote(
                id: "n2",
                scope: .project,
                projectId: "p-other",
                name: "build-cmd.md",
                description: "Run swift test",
                body: "Run swift test",
                updatedAt: "2026-12-03T00:00:00Z"
            ),
            MemoryNote(
                id: "n3",
                scope: .bot,
                botId: "b1",
                name: "voice.md",
                description: "Concise",
                body: "Concise",
                updatedAt: "2026-12-03T00:00:00Z"
            ),
        ]

        let sections = MemoryCatalog.sections(notes: notes, projects: projects, bots: bots)
        #expect(sections.map(\.key) == ["personal", "project:p1", "bot:b1", "project:p-other"])
        #expect(sections[0].notes.map(\.id) == ["n1"])
        #expect(sections[1].notes.isEmpty)
        #expect(sections[1].description == "Your work in anvia-hq/aven, for its threads.")
        #expect(sections[2].notes.map(\.id) == ["n3"])
        #expect(sections[3].label == "A project of another workspace")
        #expect(sections[3].notes.map(\.id) == ["n2"])

        let goneEvent = MemoryEvent(
            id: "e1",
            scope: .bot,
            botId: "missing-bot",
            name: "old.md",
            action: .removed,
            source: .person,
            at: "2026-12-03T00:00:00Z"
        )
        #expect(MemoryCatalog.folderLabel(for: goneEvent, in: sections) == "A folder that is gone")
    }

    @Test func validatesNoteNamesLikeProtocol() {
        #expect(MemoryCatalog.isValidNoteName("prefers-small-commits.md"))
        #expect(MemoryCatalog.isValidNoteName("a.md"))
        #expect(!MemoryCatalog.isValidNoteName("Prefers.md"))
        #expect(!MemoryCatalog.isValidNoteName("notes.txt"))
        #expect(!MemoryCatalog.isValidNoteName(".hidden.md"))
        #expect(!MemoryCatalog.isValidNoteName("a b.md"))
        #expect(!MemoryCatalog.isValidNoteName("a.md\n"))
    }
}
