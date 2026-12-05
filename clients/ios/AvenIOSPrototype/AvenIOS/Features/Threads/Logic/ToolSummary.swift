import Foundation

/// One line for a group of steps, as Aven's web transcript words it
/// (`apps/platform/src/modules/threads/tool-summary.ts`): "Ran 3 commands, edited 2 files, used
/// a tool". Counts by kind of tool, in the order kinds first appear; edits count distinct files.
/// A group without tool calls is "Thought".
enum ToolSummary {
    private enum Kind: Hashable {
        case command, processes, edit, read, list, search, webPage, image, browser, subagent, tasks, artifacts, fetch,
            computer, other

        func label(_ count: Int) -> String {
            switch self {
            case .command: "ran \(plural(count, "command"))"
            case .processes: "checked processes"
            case .edit: "edited \(plural(count, "file"))"
            case .read: "read \(plural(count, "file"))"
            case .list: "listed \(plural(count, "directory", "directories"))"
            case .search: count == 1 ? "searched once" : "searched \(count) times"
            case .webPage: "read \(plural(count, "web page"))"
            case .image: count == 1 ? "inspected an image" : "inspected \(count) images"
            case .browser: "used the browser"
            case .subagent: "ran \(plural(count, "subagent"))"
            case .tasks: "updated the task list"
            case .artifacts: "showed files"
            case .fetch: "fetched from GitHub"
            case .computer: count == 1 ? "used the computer" : "used the computer \(count) times"
            case .other: "used \(plural(count, "tool"))"
            }
        }

        init(toolName: String) {
            switch toolName {
            case "exec_command", "start_process": self = .command
            case "list_processes", "read_process_logs", "stop_process", "wait_for_port", "wait_for_process", "list_ports":
                self = .processes
            case "edit", "write_file", "apply_patch": self = .edit
            case "read_file", "read_project_file": self = .read
            case "list_files": self = .list
            case "web_search", "grep", "find", "glob", "search_files": self = .search
            case "web_fetch": self = .webPage
            case "view_image": self = .image
            case "open_browser": self = .browser
            case "spawn_agent", "fork_thread", "wait_for_forks": self = .subagent
            case "todo_write": self = .tasks
            case "show_artifact", "show_image": self = .artifacts
            case "git_fetch": self = .fetch
            case "computer_status", "computer_wake": self = .computer
            default: self = .other
            }
        }
    }

    private static func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String {
        count == 1 ? "a \(one)" : "\(count) \(many ?? one + "s")"
    }

    /// The summary of the tool steps among `steps`; generations and questions don't count.
    static func label(for steps: [AgentStep]) -> String {
        let tools = steps.filter { $0.kind == .tool }
        guard !tools.isEmpty else { return "Thought" }

        var order: [Kind] = []
        var counts: [Kind: Int] = [:]
        var editedFiles: Set<String> = []
        for tool in tools {
            let kind = Kind(toolName: tool.toolName ?? tool.label)
            if counts[kind] == nil { order.append(kind) }
            if kind == .edit {
                editedFiles.insert(tool.target ?? tool.id)
                counts[kind] = editedFiles.count
            } else {
                counts[kind, default: 0] += 1
            }
        }
        let text = order.map { $0.label(counts[$0] ?? 0) }.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
