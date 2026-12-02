import AvenKit
import SwiftUI

struct PersonalVariablesView: View {
    @Environment(AppModel.self) private var model
    @State private var variables: [Variable] = []
    @State private var loaded = false
    @State private var errorMessage: String?
    @State private var editing: Variable?
    @State private var adding = false
    @State private var showingHistory = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(
                    "Yours alone, in this workspace: the agent's commands get them in every thread you send a message to, and they replace a project's or the workspace's of the same name."
                )
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)

                Divider().overlay(Theme.border)

                HStack(spacing: 8) {
                    Text("Your variables")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)
                    Spacer()
                    Button("History") { showingHistory = true }
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                    if variables.count < VariableRules.maxVariables {
                        Button("Add") { adding = true }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .foregroundStyle(Theme.foreground)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.input))
                            .accessibilityIdentifier("addVariable")
                    }
                }
                .buttonStyle(.plain)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.destructive)
                }

                if !loaded {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                } else if variables.isEmpty {
                    Text("None yet. Add a key of your own, such as a personal access token.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                } else {
                    VStack(spacing: 0) {
                        ForEach(variables) { variable in
                            VariableRow(
                                variable: variable,
                                onEdit: { editing = variable },
                                onRemove: { Task { await remove(variable) } })
                            if variable.id != variables.last?.id {
                                Divider().overlay(Theme.border)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbarBackground(Theme.background, for: .navigationBar)
        .navigationTitle("Personal variables")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $adding) {
            VariableEditorSheet(variable: nil) { await load() }
        }
        .sheet(item: $editing) { variable in
            VariableEditorSheet(variable: variable) { await load() }
        }
        .sheet(isPresented: $showingHistory) {
            VariableHistorySheet()
        }
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            variables = try await client.personalVariables()
            errorMessage = nil
        } catch {
            if !loaded { errorMessage = "Could not load variables: \(error.localizedDescription)" }
        }
        loaded = true
    }

    private func remove(_ variable: Variable) async {
        guard let client = model.client else { return }
        do {
            try await client.removePersonalVariable(name: variable.name)
            await load()
        } catch {
            errorMessage = "Could not remove variable: \(error.localizedDescription)"
        }
    }
}

private struct VariableRow: View {
    let variable: Variable
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(variable.name)
                .font(.system(.subheadline, design: .monospaced).weight(.medium))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .layoutPriority(1)
            if variable.secret {
                Text("Secret")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .foregroundStyle(Theme.foreground)
                    .background(Theme.secondary, in: Capsule())
            }
            Text(variable.shown)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onEdit) {
                Image("myna-edit").resizable().scaledToFit().frame(width: 16, height: 16)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Edit \(variable.name)")
            Button(action: onRemove) {
                Image(systemName: "trash").font(.system(size: 14))
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Remove \(variable.name)")
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.mutedForeground)
        .padding(.vertical, 10)
    }
}

private struct EditorRow: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var value = ""
}

private struct VariableEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let variable: Variable?
    let onSaved: () async -> Void

    @State private var rows: [EditorRow] = [EditorRow()]
    @State private var value = ""
    @State private var secret = false
    @State private var issues: [EnvIssue] = []
    @State private var submitting = false
    @State private var errorMessage: String?

    private var editing: Bool { variable != nil }

    private var problems: [VariableRules.Problem?] {
        rows.enumerated().map { index, row in
            VariableRules.problem(
                name: row.name, value: row.value,
                others: rows.enumerated().filter { $0.offset != index }.map(\.element.name))
        }
    }

    private func skipped(_ row: EditorRow) -> Bool {
        row.name.trimmingCharacters(in: .whitespaces).isEmpty || (secret && row.value.isEmpty)
    }

    private var entries: [ParsedEntry] {
        rows.filter { !skipped($0) }
            .map { ParsedEntry(name: $0.name.trimmingCharacters(in: .whitespaces), value: $0.value) }
    }

    private var savable: Bool {
        if editing { return !secret || !value.isEmpty || variable?.secret == false }
        let count = entries.count
        return count > 0 && count <= VariableRules.maxVariables
            && zip(rows, problems).allSatisfy { skipped($0.0) || $0.1 == nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        "The agent's commands get it in their environment, in the threads it applies to. A secret is encrypted and never shown again."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Color.clear)
                }
                if editing {
                    Section("Value") {
                        Group {
                            if secret {
                                SecureField(
                                    variable?.secret == true ? "Enter the value again" : "value", text: $value)
                            } else {
                                TextField("value", text: $value)
                            }
                        }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.body, design: .monospaced))
                        .listRowBackground(Theme.card)
                    }
                } else {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        Section {
                            rowFields(index: index, row: row)
                        } footer: {
                            if let problem = problems[index] {
                                Text(problem.text).foregroundStyle(Theme.destructive)
                            } else if skipped(row), !row.name.trimmingCharacters(in: .whitespaces).isEmpty {
                                Text("A secret needs a value, so this one is not added.")
                            }
                        }
                    }
                    Section {
                        Button("Add another") { rows.append(EditorRow()) }
                        Button("Paste .env from clipboard") { pasteClipboard() }
                    }
                    .listRowBackground(Theme.card)
                    if !issues.isEmpty {
                        Section("Skipped lines") {
                            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                                Text("\(issue.line > 0 ? "Line \(issue.line): " : "")\(issue.text) \(issue.reason)")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.destructive)
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                }
                Section {
                    Toggle("Secret", isOn: $secret)
                        .listRowBackground(Theme.card)
                } footer: {
                    if secret {
                        Text(
                            "A value of \(VariableRules.minRedactedLength) characters or more is also hidden from the output of the agent's commands. A shorter one is not."
                        )
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(Theme.destructive)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedScreen()
            .navigationTitle(editing ? "Edit \(variable?.name ?? "")" : "Add a variable")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saveLabel) { Task { await save() } }
                        .disabled(submitting || !savable)
                }
            }
            .onAppear {
                if let variable {
                    secret = variable.secret
                    value = variable.value ?? ""
                }
            }
        }
        .presentationDetents([.large])
    }

    private var saveLabel: String {
        if editing { return "Save" }
        return entries.count > 1 ? "Add \(entries.count)" : "Add"
    }

    @ViewBuilder
    private func rowFields(index: Int, row: EditorRow) -> some View {
        let binding = Binding<String>(
            get: { rows.indices.contains(index) ? rows[index].name : "" },
            set: { next in
                if VariableRules.looksLikeEnv(next), next.contains("=") {
                    applyPaste(next, at: index)
                } else if rows.indices.contains(index) {
                    rows[index].name = next
                }
            })
        let valueBinding = Binding<String>(
            get: { rows.indices.contains(index) ? rows[index].value : "" },
            set: { if rows.indices.contains(index) { rows[index].value = $0 } })
        HStack {
            TextField("DATABASE_URL", text: binding)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(.body, design: .monospaced))
            if rows.count > 1 {
                Button {
                    rows.remove(at: index)
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.mutedForeground)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove row \(index + 1)")
            }
        }
        .listRowBackground(Theme.card)
        Group {
            if secret {
                SecureField("value", text: valueBinding)
            } else {
                TextField("value", text: valueBinding)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .font(.system(.body, design: .monospaced))
        .listRowBackground(Theme.card)
    }

    private func pasteClipboard() {
        guard let text = UIPasteboard.general.string else { return }
        let target = rows.firstIndex { $0.name.isEmpty && $0.value.isEmpty } ?? rows.count - 1
        applyPaste(text, at: target)
    }

    private func applyPaste(_ text: String, at index: Int) {
        let parsed = VariableRules.parseEnv(text)
        issues = parsed.issues
        guard !parsed.entries.isEmpty else { return }
        var next = rows
        let blank = next.indices.contains(index) && next[index].name.isEmpty && next[index].value.isEmpty
        let insertAt = blank ? index : min(index + 1, next.count)
        if blank { next.remove(at: index) }
        next.insert(contentsOf: parsed.entries.map { EditorRow(name: $0.name, value: $0.value) }, at: insertAt)
        var seen = Set<String>()
        rows = next.reversed().filter { row in
            let name = row.name.trimmingCharacters(in: .whitespaces)
            return name.isEmpty || seen.insert(name).inserted
        }.reversed()
    }

    private func save() async {
        guard let client = model.client else { return }
        submitting = true
        defer { submitting = false }
        do {
            if let variable {
                try await client.setPersonalVariable(name: variable.name, value: value, secret: secret)
            } else {
                for entry in entries {
                    try await client.setPersonalVariable(name: entry.name, value: entry.value, secret: secret)
                }
            }
            await onSaved()
            dismiss()
        } catch {
            errorMessage = "Could not save variable: \(error.localizedDescription)"
        }
    }
}

private struct VariableHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var events: [VariableEvent] = []
    @State private var loaded = false

    private static let verbs = ["created": "created", "updated": "changed", "removed": "removed"]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Who created, changed or removed each variable. The values are never kept.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Color.clear)
                }
                if loaded && events.isEmpty {
                    Text("Nothing has been changed yet.")
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                }
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("\(event.actor ?? "Someone") \(Self.verbs[event.action] ?? event.action)")
                                .foregroundStyle(Theme.foreground)
                            Text(event.name)
                                .font(.system(.subheadline, design: .monospaced))
                                .foregroundStyle(Theme.foreground)
                            if event.secret {
                                Text("Secret")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.secondary, in: Capsule())
                            }
                        }
                        .font(.subheadline)
                        Text(subtitle(event))
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedScreen()
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                events = (try? await model.client?.personalVariableHistory()) ?? []
                loaded = true
            }
        }
    }

    private func subtitle(_ event: VariableEvent) -> String {
        var text = event.createdAt
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: event.createdAt) ?? ISO8601DateFormatter().date(from: event.createdAt) {
            text = RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
        }
        return event.source == "agent" ? "\(text) · asked for by the agent" : text
    }
}
