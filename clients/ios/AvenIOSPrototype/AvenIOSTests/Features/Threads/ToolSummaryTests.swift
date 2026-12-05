import Foundation
import Testing

@testable import AvenIOS

/// Same cases as Aven's `tool-summary.test.ts`, plus each kind's wording.
@Suite("ToolSummary")
struct ToolSummaryTests {
    private func tool(_ id: String, _ name: String, target: String? = nil) -> AgentStep {
        AgentStep(id: id, kind: .tool, label: name, detail: "", isLive: false, target: target, toolName: name)
    }

    @Test func groupsByKindAndCountsDistinctEditedFiles() {
        let steps = [
            tool("c1", "exec_command", target: "bun test"),
            tool("c2", "exec_command", target: "bun check"),
            tool("c3", "exec_command", target: "bun lint"),
            tool("e1", "edit", target: "src/a.ts"),
            tool("e2", "edit", target: "src/a.ts"),
            tool("e3", "apply_patch", target: "src/b.ts"),
            tool("o1", "custom_mcp_tool"),
        ]
        #expect(ToolSummary.label(for: steps) == "Ran 3 commands, edited 2 files, used a tool")
    }

    @Test func noToolCallsIsThought() {
        #expect(ToolSummary.label(for: []) == "Thought")
        #expect(ToolSummary.label(for: [AgentStep(id: "g", kind: .generation, label: "Thinking", detail: "", isLive: false)]) == "Thought")
    }

    @Test func imageBrowserAndSubagents() {
        let steps = [
            tool("i1", "view_image", target: "shot.png"),
            tool("b1", "open_browser", target: "http://localhost:5173"),
            tool("s1", "spawn_agent", target: "audit"),
            tool("s2", "spawn_agent", target: "tests"),
        ]
        #expect(ToolSummary.label(for: steps) == "Inspected an image, used the browser, ran 2 subagents")
    }

    @Test(arguments: [
        ("read_file", 2, "Read 2 files"),
        ("list_files", 1, "Listed a directory"),
        ("list_files", 3, "Listed 3 directories"),
        ("grep", 1, "Searched once"),
        ("glob", 4, "Searched 4 times"),
        ("web_fetch", 2, "Read 2 web pages"),
        ("list_processes", 3, "Checked processes"),
        ("todo_write", 2, "Updated the task list"),
        ("show_artifact", 1, "Showed files"),
        ("git_fetch", 1, "Fetched from GitHub"),
        ("computer_status", 2, "Used the computer 2 times"),
    ])
    func wording(name: String, count: Int, expected: String) {
        let steps = (0..<count).map { tool("\(name)-\($0)", name, target: "t\($0)") }
        #expect(ToolSummary.label(for: steps) == expected)
    }

    @Test func narratedStepsStillGroupByToolName() {
        let narrated = AgentStep(
            id: "n", kind: .tool, label: "Running the test suite", detail: "", isLive: false, target: "pnpm test", toolName: "exec_command")
        #expect(ToolSummary.label(for: [narrated]) == "Ran a command")
    }
}
