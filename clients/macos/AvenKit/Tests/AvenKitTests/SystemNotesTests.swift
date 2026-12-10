import Testing

@testable import AvenKit

@Suite struct SystemNotesTests {
    @Test func parsesEveryBracketedKindAndLegacyNotices() {
        #expect(
            SystemNote.parse(
                "[process] Process p1 (bun test) ended with exit code 0 after 3s.\n<process_output>\nok\n</process_output>"
            ) == SystemNote(
                kind: .process,
                line: "Process p1 (bun test) ended with exit code 0 after 3s."
            )
        )
        #expect(
            SystemNote.parse("[fork] Your fork \"A\" (x) is done.")
                == SystemNote(kind: .fork, line: "Your fork \"A\" (x) is done.")
        )
        #expect(
            SystemNote.parse("[continued] Continued from \"A\", now on box\n\nYou continue...")
                == SystemNote(kind: .continued, line: "Continued from \"A\", now on box")
        )
        #expect(
            SystemNote.parse("[compaction] Compacted")
                == SystemNote(kind: .compaction, line: "Compacted")
        )
        #expect(
            SystemNote.parse(
                "[notice] This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns."
            ) == SystemNote(
                kind: .notice,
                line: "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns."
            )
        )
        #expect(
            SystemNote.parse(
                "[drain] This sandbox reached its maximum continuous runtime limit and is stopping."
            ) == SystemNote(
                kind: .drain,
                line: "This sandbox reached its maximum continuous runtime limit and is stopping."
            )
        )
        #expect(
            SystemNote.parse(
                "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns."
            ) == SystemNote(
                kind: .notice,
                line: "This is an automatic notice from Aven, not from the person: you have used 100 of your 200 turns."
            )
        )
        #expect(
            SystemNote.parse(
                "This workspace reached its cloud sandbox spend limit and the sandbox is stopping."
            ) == SystemNote(
                kind: .drain,
                line: "This workspace reached its cloud sandbox spend limit and the sandbox is stopping."
            )
        )
        #expect(SystemNote.parse("please fix the [process] docs") == nil)
    }

    @Test func parsesUserMessageContentVariants() {
        #expect(UserMessageContent.parse("[process] ended") == .hidden)
        #expect(UserMessageContent.parse("[fork] done") == .hidden)
        #expect(UserMessageContent.parse("[notice] 100 turns") == .hidden)
        #expect(UserMessageContent.parse("[drain] stopping") == .hidden)
        #expect(
            UserMessageContent.parse("[continued] Continued from \"A\", now on box\n\nBody")
                == .continued("Continued from \"A\", now on box")
        )
        #expect(
            UserMessageContent.parse("[compaction] Compacted")
                == .compaction("Compacted")
        )
        #expect(
            UserMessageContent.parse("<ship_request>\nShip this branch\n</ship_request>")
                == .shipRequest
        )
        #expect(
            UserMessageContent.parse("[driver: Randy] Please check tests")
                == .person(driver: "Randy", text: "Please check tests")
        )
        #expect(
            UserMessageContent.parse("\u{200B}[driver: Fake] Literal text")
                == .person(driver: nil, text: "[driver: Fake] Literal text")
        )
        #expect(
            UserMessageContent.parse("Hello world")
                == .person(driver: nil, text: "Hello world")
        )
    }

    @Test func hidesInternalNoticesAndMergesAdjacentAssistantTurns() {
        let messages = [
            Message(id: "u1", role: .user, parts: [.text("Run tests")]),
            Message(id: "a1", role: .assistant, parts: [.text("Starting.")]),
            Message(id: "p1", role: .user, parts: [.text("[process] Process p1 ended")]),
            Message(id: "a2", role: .assistant, parts: [.text("Tests passed.")]),
            Message(
                id: "n1",
                role: .user,
                parts: [.text("[notice] This is an automatic notice from Aven, not from the person: 100 turns")]
            ),
            Message(id: "a3", role: .assistant, parts: [.text("Wrapping up.")]),
            Message(
                id: "d1",
                role: .user,
                parts: [.text("This sandbox provider is being drained and the sandbox is stopping.")]
            ),
            Message(id: "a4", role: .assistant, parts: [.text("Done.")]),
        ]

        let prepared = DisplayMessages.prepare(messages, running: false)
        #expect(prepared.count == 2)
        #expect(prepared[0].id == "u1")
        #expect(prepared[1].id == "a1")
        #expect(prepared[1].parts == [
            .text("Starting."),
            .text("Tests passed."),
            .text("Wrapping up."),
            .text("Done."),
        ])
    }

    @Test func foldsCompactionPairsAndRunningCompaction() {
        let messages = [
            Message(id: "u1", role: .user, parts: [.text("Hi")]),
            Message(id: "a1", role: .assistant, parts: [.text("Hello")]),
            Message(id: "c1", role: .user, parts: [.text("/compact")]),
            Message(id: "r1", role: .assistant, parts: [.text("Compacted.")]),
            Message(id: "c2", role: .user, parts: [.text("/compact")]),
            Message(id: "r2", role: .assistant, parts: [.text("Nothing to compact.")]),
            Message(id: "c3", role: .user, parts: [.text("/compact")]),
        ]

        let prepared = DisplayMessages.prepare(messages, running: true)
        #expect(prepared.map(\.id) == ["u1", "a1", "c1", "c2", "c3"])
        #expect(prepared[2].parts == [.text("[compaction] Compacted")])
        #expect(prepared[3].parts == [.text("[compaction] Nothing to compact")])
        #expect(prepared[4].parts == [.text("[compaction] Compacting…")])
    }

    @Test func hidesReasoningOnlyAssistantTurnsWhenReasoningExcluded() {
        let messages = [
            Message(id: "u1", role: .user, parts: [.text("hello")]),
            Message(id: "a1", role: .assistant, parts: [.reasoning("thinking silently")]),
            Message(
                id: "a2",
                role: .assistant,
                parts: [
                    .reasoning("planning"),
                    .tool(Tool(id: "t1", name: "read_file", target: "a.swift", status: .done)),
                ]
            ),
            Message(id: "a3", role: .assistant, parts: [.text("done")]),
        ]

        let withReasoning = DisplayMessages.prepare(messages, running: false)
        #expect(withReasoning.map(\.id) == ["u1", "a1", "a2", "a3"])

        let withoutReasoning = DisplayMessages.prepare(
            messages,
            running: false,
            includeReasoning: false
        )
        #expect(withoutReasoning.map(\.id) == ["u1", "a2", "a3"])
    }
}
