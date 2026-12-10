import AvenKit
import SwiftUI

enum AssistantBlock: Identifiable {
    case text(id: String, String)
    case tools(id: String, [Tool])
    case question(id: String, Tool)
    case artifacts(id: String, [ToolArtifact])

    var id: String {
        switch self {
        case .text(let id, _): return id
        case .tools(let id, _): return id
        case .question(let id, _): return id
        case .artifacts(let id, _): return id
        }
    }
}

enum AssistantBlockBuilder {
    static func blocks(from parts: [Part]) -> [AssistantBlock] {
        var result: [AssistantBlock] = []
        var pendingGroup: [Tool] = []

        func flushGroup() {
            guard !pendingGroup.isEmpty else { return }
            let id = "group-\(pendingGroup.first?.id ?? UUID().uuidString)"
            result.append(.tools(id: id, pendingGroup))
            pendingGroup.removeAll()
        }

        for (index, part) in parts.enumerated() {
            switch part {
            case .text(let text):
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    flushGroup()
                    result.append(.text(id: "text-\(index)", text))
                }
            case .reasoning:
                break
            case .tool(let tool):
                if let questions = tool.questions, !questions.isEmpty {
                    flushGroup()
                    result.append(.question(id: "q-\(tool.id)", tool))
                } else if let artifacts = tool.artifacts, !artifacts.isEmpty {
                    flushGroup()
                    result.append(.artifacts(id: "a-\(tool.id)", artifacts))
                } else {
                    pendingGroup.append(tool)
                }
            }
        }

        flushGroup()
        return result
    }

    static func foldedSteps(
        from blocks: [AssistantBlock]
    ) -> (steps: [AssistantBlock], kept: [AssistantBlock], answer: AssistantBlock)? {
        guard let answer = blocks.last, case .text = answer else { return nil }
        let before = Array(blocks.dropLast())
        let kept = before.filter {
            switch $0 {
            case .question, .artifacts: return true
            case .text, .tools: return false
            }
        }
        let steps = before.filter {
            switch $0 {
            case .question, .artifacts: return false
            case .text, .tools: return true
            }
        }
        guard !steps.isEmpty else { return nil }
        return (steps, kept, answer)
    }

    static func summarizeBlocks(_ blocks: [AssistantBlock]) -> String {
        let tools = blocks.flatMap { block -> [Tool] in
            if case .tools(_, let tools) = block {
                return tools
            }
            return []
        }
        return ToolSummary.summarize(tools)
    }
}

private enum ToolSummary {
    private static func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String {
        count == 1 ? "a \(one)" : "\(count) \(many ?? "\(one)s")"
    }

    private enum Kind: Hashable {
        case command, processes, edit, read, list, search, webPage, image, browser, subagent, tasks, artifacts, fetch, computer, other

        func label(count: Int) -> String {
            switch self {
            case .command: return "ran \(plural(count, "command"))"
            case .processes: return "checked processes"
            case .edit: return "edited \(plural(count, "file"))"
            case .read: return "read \(plural(count, "file"))"
            case .list: return "listed \(plural(count, "directory", "directories"))"
            case .search: return count == 1 ? "searched once" : "searched \(count) times"
            case .webPage: return "read \(plural(count, "web page"))"
            case .image: return count == 1 ? "inspected an image" : "inspected \(count) images"
            case .browser: return "used the browser"
            case .subagent: return "ran \(plural(count, "subagent"))"
            case .tasks: return "updated the task list"
            case .artifacts: return "showed files"
            case .fetch: return "fetched from GitHub"
            case .computer: return count == 1 ? "used the computer" : "used the computer \(count) times"
            case .other: return "used \(plural(count, "tool"))"
            }
        }
    }

    private static func kind(of name: String) -> Kind {
        switch name {
        case "exec_command", "start_process": return .command
        case "list_processes", "read_process_logs", "stop_process", "wait_for_port", "wait_for_process", "list_ports":
            return .processes
        case "edit", "write_file", "apply_patch": return .edit
        case "read_file", "read_project_file": return .read
        case "list_files": return .list
        case "web_search", "grep", "find", "glob", "search_files": return .search
        case "web_fetch": return .webPage
        case "view_image": return .image
        case "open_browser": return .browser
        case "spawn_agent", "fork_thread", "wait_for_forks": return .subagent
        case "todo_write": return .tasks
        case "show_artifact", "show_image": return .artifacts
        case "git_fetch": return .fetch
        case "computer_status", "computer_wake": return .computer
        default: return .other
        }
    }

    static func summarize(_ tools: [Tool]) -> String {
        guard !tools.isEmpty else { return "Steps" }
        var order: [Kind] = []
        var counts: [Kind: Int] = [:]
        var editedFiles = Set<String>()

        for tool in tools {
            let k = kind(of: tool.name)
            if counts[k] == nil { order.append(k) }
            if k == .edit {
                editedFiles.insert(tool.target.isEmpty ? tool.id : tool.target)
                counts[k] = editedFiles.count
            } else {
                counts[k, default: 0] += 1
            }
        }

        let joined = order.compactMap { k in counts[k].map { k.label(count: $0) } }.joined(separator: ", ")
        guard let first = joined.first else { return "Steps" }
        return first.uppercased() + joined.dropFirst()
    }
}

struct WorkedStepsView: View {
    let steps: [AssistantBlock]
    let live: Bool
    @State private var expanded = false

    var body: some View {
        let label = AssistantBlockBuilder.summarizeBlocks(steps)

        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    Text(label)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(.secondary)
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(steps) { block in
                        switch block {
                        case .tools(_, let tools):
                            ToolGroupEntriesView(tools: tools)
                        default:
                            AssistantBlockView(block: block, live: false)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }
}

struct AssistantBlockView: View {
    let block: AssistantBlock
    let live: Bool

    var body: some View {
        switch block {
        case .text(_, let text):
            MarkdownView(content: text)
        case .tools(_, let tools):
            ToolGroupView(tools: tools, live: live)
        case .question(_, let tool):
            QuestionSummaryCard(tool: tool)
        case .artifacts(_, let artifacts):
            ArtifactSummaryList(artifacts: artifacts)
        }
    }
}

struct ToolGroupView: View {
    let tools: [Tool]
    let live: Bool
    @State private var expanded: Bool

    init(tools: [Tool], live: Bool) {
        self.tools = tools
        self.live = live
        self._expanded = State(initialValue: live)
    }

    private var isRunning: Bool {
        tools.contains { $0.status == .running }
    }

    private var hasError: Bool {
        tools.contains { $0.status == .error }
    }

    private var totalDiffStat: (additions: Int, deletions: Int) {
        var additions = 0
        var deletions = 0
        for tool in tools {
            for line in tool.diff ?? [] {
                if line.type == .add { additions += 1 }
                else if line.type == .del { deletions += 1 }
            }
        }
        return (additions, deletions)
    }

    var body: some View {
        let summary = ToolSummary.summarize(tools)
        let stat = totalDiffStat

        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    if isRunning {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }

                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(hasError ? Color.secondary.opacity(0.75) : .secondary)
                        .lineLimit(1)

                    if stat.additions > 0 || stat.deletions > 0 {
                        DiffStatView(additions: stat.additions, deletions: stat.deletions)
                    }

                    if hasError {
                        Image(systemName: "exclamationmark.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary.opacity(0.7))
                    }
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.plain)

            if expanded {
                ToolGroupEntriesView(tools: tools)
                    .padding(.top, 2)
            }
        }
    }
}

private struct ToolGroupEntriesView: View {
    let tools: [Tool]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Rectangle()
                .fill(Color.primary.opacity(0.14))
                .frame(width: 1)
                .padding(.leading, 5)
                .padding(.trailing, 11)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(tools) { tool in
                    ToolCallRowView(tool: tool)
                }
            }
        }
    }
}

private enum ToolCallIcon {
    struct Spec {
        let symbol: String
        let showsErrorState: Bool
    }

    private static let testPattern = #/\b(bun\s+test|vitest|jest|pytest|cargo\s+test|go\s+test|swift\s+test|playwright\s+test|npm\s+(run\s+)?test|pnpm\s+(run\s+)?test|yarn\s+test|rspec|phpunit)\b/#.ignoresCase()
    private static let typecheckPattern = #/\b(typecheck|tsc\b|bun\s+check|mypy|pyright|cargo\s+check)\b/#.ignoresCase()
    private static let lintPattern = #/\b(oxlint|eslint|bun\s+run\s+lint|bun\s+lint|biome|ruff|clippy|format:check|bun\s+fmt)\b/#.ignoresCase()
    private static let buildPattern = #/\b((bun|npm|pnpm|yarn)\s+(run\s+)?build|vite\s+build|cargo\s+build|swift\s+build|next\s+build)\b/#.ignoresCase()
    private static let browserPattern = #/\b(playwright|puppeteer|chromium|headless|curl\s+https?://(localhost|127\.0\.0\.1))\b/#.ignoresCase()
    private static let gitPattern = #/\b(gh\s+pr\s+(create|checks)|gh\s+run\s+(view|watch|list)|git\s+(push|commit|fetch|pull|merge|rebase))\b/#.ignoresCase()

    static func spec(for tool: Tool) -> Spec {
        switch tool.name {
        case "exec_command", "start_process":
            return commandSpec(for: tool)
        case "read_file", "read_project_file", "edit", "write_file", "apply_patch":
            return Spec(symbol: "doc.text", showsErrorState: false)
        case "list_files":
            return Spec(symbol: "folder", showsErrorState: false)
        case "web_search", "grep", "find", "glob", "search_files":
            return Spec(symbol: "magnifyingglass", showsErrorState: false)
        case "web_fetch":
            return Spec(symbol: "globe", showsErrorState: false)
        case "view_image", "show_image":
            return Spec(symbol: "photo", showsErrorState: false)
        case "show_artifact":
            return Spec(symbol: "doc", showsErrorState: false)
        case "open_browser", "wait_for_port":
            return Spec(symbol: "safari", showsErrorState: false)
        case "spawn_agent", "fork_thread", "wait_for_forks":
            return Spec(symbol: "sparkles", showsErrorState: false)
        case "todo_write":
            return Spec(symbol: "checklist", showsErrorState: false)
        case "git_fetch":
            return Spec(symbol: "arrow.triangle.branch", showsErrorState: false)
        case "computer_status", "computer_wake":
            return Spec(symbol: "desktopcomputer", showsErrorState: false)
        case "list_processes", "read_process_logs", "stop_process", "wait_for_process", "list_ports":
            return Spec(symbol: "terminal", showsErrorState: false)
        default:
            if tool.status == .error {
                return Spec(symbol: "exclamationmark.triangle", showsErrorState: true)
            }
            return Spec(symbol: "terminal", showsErrorState: false)
        }
    }

    private static func commandSpec(for tool: Tool) -> Spec {
        if tool.status == .error {
            return Spec(symbol: "exclamationmark.triangle", showsErrorState: true)
        }
        let cmd = tool.target
        if cmd.contains(testPattern) {
            return Spec(symbol: "checkmark", showsErrorState: false)
        }
        if cmd.contains(typecheckPattern) || cmd.contains(lintPattern) {
            return Spec(symbol: "chevron.left.forwardslash.chevron.right", showsErrorState: false)
        }
        if cmd.contains(buildPattern) {
            return Spec(symbol: "hammer", showsErrorState: false)
        }
        if cmd.contains(gitPattern) {
            return Spec(symbol: "arrow.triangle.branch", showsErrorState: false)
        }
        if cmd.contains(browserPattern) {
            return Spec(symbol: "safari", showsErrorState: false)
        }
        return Spec(symbol: "terminal", showsErrorState: false)
    }
}

struct ToolCallRowView: View {
    let tool: Tool
    @State private var expanded = false
    @ScaledMetric(relativeTo: .caption2) private var iconWidth: CGFloat = 14

    private static let verbs: [String: (running: String, done: String)] = [
        "read_file": ("Reading", "Read"),
        "write_file": ("Writing", "Wrote"),
        "edit": ("Editing", "Edited"),
        "list_files": ("Listing", "Listed"),
        "exec_command": ("Running", "Ran"),
        "start_process": ("Starting", "Started"),
        "list_processes": ("Listing processes", "Listed processes"),
        "wait_for_process": ("Waiting for", "Waited for"),
        "read_process_logs": ("Reading logs of", "Read logs of"),
        "stop_process": ("Stopping", "Stopped"),
        "wait_for_forks": ("Waiting for forks", "Waited for forks"),
        "wait_for_port": ("Waiting for port", "Port ready"),
        "list_ports": ("Listing ports", "Listed ports"),
        "web_search": ("Searching", "Searched"),
        "web_fetch": ("Fetching", "Fetched"),
        "grep": ("Searching for", "Searched for"),
        "find": ("Finding", "Found"),
        "glob": ("Matching", "Matched"),
        "todo_write": ("Updating tasks", "Updated tasks"),
        "show_artifact": ("Showing", "Showed"),
        "show_image": ("Showing", "Showed"),
        "git_fetch": ("Fetching", "Fetched"),
        "computer_status": ("Checking the computer", "Checked the computer"),
        "computer_wake": ("Waking the computer", "Woke the computer"),
    ]

    private var verb: String {
        let pair = Self.verbs[tool.name] ?? ("Running \(tool.name)", "Ran \(tool.name)")
        return tool.status == .running ? pair.running : pair.done
    }

    private var expandable: Bool {
        !(tool.diff ?? []).isEmpty || !(tool.output ?? "").isEmpty
    }

    private var additions: Int {
        (tool.diff ?? []).filter { $0.type == .add }.count
    }

    private var deletions: Int {
        (tool.diff ?? []).filter { $0.type == .del }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                guard expandable else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    expanded.toggle()
                }
            } label: {
                let iconSpec = tool.status == .running ? nil : ToolCallIcon.spec(for: tool)
                HStack(spacing: 6) {
                    if let iconSpec {
                        Image(systemName: iconSpec.symbol)
                            .font(.caption2)
                            .imageScale(.small)
                            .foregroundStyle(tool.status == .error ? Color.secondary.opacity(0.6) : .secondary)
                            .frame(minWidth: iconWidth, alignment: .center)
                            .accessibilityHidden(true)
                    } else {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: iconWidth, height: iconWidth)
                    }

                    Text(verb)
                        .font(.caption)
                        .foregroundStyle(tool.status == .error ? Color.secondary.opacity(0.6) : .secondary)

                    if !tool.target.isEmpty {
                        Text(tool.target)
                            .font(.caption.monospaced())
                            .foregroundStyle(tool.status == .error ? Color.secondary.opacity(0.45) : Color.secondary.opacity(0.72))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    if tool.diff != nil {
                        DiffStatView(additions: additions, deletions: deletions)
                    }

                    if tool.status == .error && iconSpec?.showsErrorState != true {
                        Image(systemName: "exclamationmark.circle")
                            .font(.caption2)
                            .foregroundStyle(.secondary.opacity(0.6))
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(.plain)
            .disabled(!expandable)

            if expanded {
                if let diff = tool.diff, !diff.isEmpty {
                    DiffBlockView(lines: diff)
                        .padding(.bottom, 4)
                } else if let output = tool.output, !output.isEmpty {
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(output)
                            .font(.caption2.monospaced())
                            .foregroundStyle(tool.status == .error ? .red : .primary)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(maxHeight: 220)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(tool.status == .error ? Color.red.opacity(0.3) : Color.primary.opacity(0.10), lineWidth: 1)
                    )
                    .padding(.bottom, 4)
                }
            }
        }
    }
}

private struct DiffStatView: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 4) {
            if additions > 0 {
                Text("+\(additions)")
                    .foregroundStyle(.green)
            }
            if deletions > 0 {
                Text("-\(deletions)")
                    .foregroundStyle(.red)
            }
        }
        .font(.caption2.monospaced())
    }
}

private struct DiffBlockView: View {
    let lines: [DiffLine]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 6) {
                        Text(prefix(line.type))
                            .foregroundStyle(color(line.type))
                        Text(line.text)
                            .foregroundStyle(color(line.type))
                    }
                    .font(.caption2.monospaced())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 1.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(background(line.type))
                }
            }
            .padding(.vertical, 6)
        }
        .frame(maxHeight: 240)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    private func prefix(_ type: DiffLine.Kind) -> String {
        switch type {
        case .add: return "+"
        case .del: return "-"
        case .ctx: return " "
        }
    }

    private func color(_ type: DiffLine.Kind) -> Color {
        switch type {
        case .add: return .green
        case .del: return .red
        case .ctx: return .secondary
        }
    }

    private func background(_ type: DiffLine.Kind) -> Color {
        switch type {
        case .add: return Color.green.opacity(0.12)
        case .del: return Color.red.opacity(0.12)
        case .ctx: return .clear
        }
    }
}

private struct QuestionSummaryCard: View {
    let tool: Tool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array((tool.questions ?? []).enumerated()), id: \.offset) { _, question in
                Text(question.text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

private struct ArtifactSummaryList: View {
    let artifacts: [ToolArtifact]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(artifacts.enumerated()), id: \.offset) { _, artifact in
                HStack(spacing: 8) {
                    Image(systemName: "doc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(artifact.title ?? artifact.caption ?? artifact.name)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }
}
