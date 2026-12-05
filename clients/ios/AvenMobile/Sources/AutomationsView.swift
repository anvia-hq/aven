import AvenKit
import SwiftUI

enum AutomationFilter: String, CaseIterable, Identifiable {
    case all
    case schedule
    case webhook
    case paused

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All"
        case .schedule: return "Schedules"
        case .webhook: return "Webhooks"
        case .paused: return "Paused"
        }
    }
}

struct AutomationsView: View {
    @Environment(AppModel.self) private var model
    @Binding var filter: AutomationFilter
    @Binding var selectedId: String?
    var onOpenSidebar: () -> Void
    var onOpenThread: (String) -> Void

    @State private var showNewSheet = false

    private var visibleAutomations: [Automation] {
        model.automations.filter { automation in
            if let selectedId {
                return automation.id == selectedId
            }
            switch filter {
            case .all: return true
            case .schedule: return automation.triggerKind == .schedule
            case .webhook: return automation.triggerKind == .webhook
            case .paused: return !automation.enabled
            }
        }
    }

    private func count(for item: AutomationFilter) -> Int {
        switch item {
        case .all: return model.automations.count
        case .schedule: return model.automations.filter { $0.triggerKind == .schedule }.count
        case .webhook: return model.automations.filter { $0.triggerKind == .webhook }.count
        case .paused: return model.automations.filter { !$0.enabled }.count
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Trigger autonomous coding threads from webhooks or recurring schedules.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)

                    filterBar

                    if !model.automationsLoaded && model.automations.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 160)
                    } else if model.automations.isEmpty {
                        emptyState
                    } else if visibleAutomations.isEmpty {
                        Text("No matching automations.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(visibleAutomations) { automation in
                                AutomationCard(
                                    automation: automation,
                                    onOpenThread: onOpenThread
                                )
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .refreshable {
                await model.refresh()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Automations")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSidebar) {
                        Image("myna-panel-left")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Open sidebar")
                    .accessibilityIdentifier("sidebarToggle")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showNewSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New automation")
                }
            }
            .sheet(isPresented: $showNewSheet) {
                NewAutomationSheet()
            }
            .task {
                if !model.automationsLoaded {
                    await model.refresh()
                }
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AutomationFilter.allCases) { item in
                    let selected = selectedId == nil && filter == item
                    let n = count(for: item)
                    Button {
                        selectedId = nil
                        filter = item
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.label)
                                .font(.caption.weight(selected ? .semibold : .medium))
                            if n > 0 {
                                Text("\(n)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(selected ? Theme.primaryForeground.opacity(0.85) : Theme.mutedForeground)
                            }
                        }
                        .foregroundStyle(selected ? Theme.primaryForeground : Theme.foreground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            selected ? Theme.primary : Theme.card,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule()
                                .stroke(selected ? Color.clear : Theme.border, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image("myna-lightning")
                .resizable()
                .scaledToFit()
                .frame(width: 28, height: 28)
                .foregroundStyle(Theme.mutedForeground)

            Text("No automations yet")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foreground)

            Text("Connect a webhook (Sentry, Slack, GitHub) or schedule to automatically reproduce bugs, patch code, run checks, and open pull requests.")
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center)

            Button {
                showNewSheet = true
            } label: {
                Label("New automation", systemImage: "plus")
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 32)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }
}

private struct AutomationCard: View {
    @Environment(AppModel.self) private var model
    let automation: Automation
    var onOpenThread: (String) -> Void

    @State private var showHistory = false
    @State private var runs: [AutomationRun] = []
    @State private var loadingRuns = false
    @State private var triggering = false
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: automation.triggerKind == .webhook ? "link" : "clock")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text(automation.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        badge(automation.projectName, background: Theme.secondary, foreground: Theme.foreground)
                        if let lastStatus = automation.lastStatus {
                            statusBadge(lastStatus)
                        }
                        if !automation.enabled {
                            badge("Paused", background: Theme.secondary, foreground: Theme.mutedForeground)
                        }
                    }
                }

                Spacer(minLength: 0)

                Toggle("", isOn: Binding(
                    get: { automation.enabled },
                    set: { enabled in
                        Task { await model.setAutomationEnabled(automation, enabled: enabled) }
                    }
                ))
                .labelsHidden()
                .tint(Theme.success)
            }

            Text(automation.prompt)
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .lineLimit(2)

            VStack(alignment: .leading, spacing: 4) {
                if automation.triggerKind == .webhook, let path = automation.webhookPath {
                    Text("/api\(path)/…")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedForeground)
                } else if automation.triggerKind == .schedule, let cron = automation.cron {
                    Text("\(cron) (\(automation.timezone ?? "UTC"))")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedForeground)
                }

                HStack(spacing: 12) {
                    Text(automation.lastRunAt.map { "Last ran \(relativeDate($0))" } ?? "Never ran")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)

                    if let lastThreadId = automation.lastThreadId {
                        Button {
                            onOpenThread(lastThreadId)
                        } label: {
                            HStack(spacing: 3) {
                                Text("Latest thread")
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    Task { await handleRunNow() }
                } label: {
                    HStack(spacing: 5) {
                        if triggering {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "play.fill")
                                .font(.system(size: 10))
                        }
                        Text(triggering ? "Starting…" : "Run now")
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(triggering)

                Button {
                    Task { await toggleHistory() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .rotationEffect(.degrees(showHistory ? 90 : 0))
                        Text("Run history")
                            .font(.caption)
                    }
                    .foregroundStyle(Theme.mutedForeground)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)

                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(automation.name)")
            }

            if showHistory {
                runsList
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
        .confirmationDialog(
            "Remove \(automation.name)?",
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                Task { await model.deleteAutomation(automation) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var runsList: some View {
        if loadingRuns {
            Text("Loading recent runs…")
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.top, 4)
        } else if runs.isEmpty {
            Text("No runs yet.")
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
                .padding(.top, 4)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(runs.enumerated()), id: \.element.id) { index, run in
                    HStack(spacing: 8) {
                        runGlyph(run.status)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(run.triggerSummary)
                                .font(.caption)
                                .foregroundStyle(Theme.foreground)
                                .lineLimit(1)
                            if let error = run.error, !error.isEmpty {
                                Text(error)
                                    .font(.caption2)
                                    .foregroundStyle(Color.red)
                                    .lineLimit(1)
                            }
                        }

                        Spacer(minLength: 0)

                        Text(relativeDate(run.createdAt))
                            .font(.caption2)
                            .foregroundStyle(Theme.mutedForeground)

                        if let threadId = run.threadId {
                            Button {
                                onOpenThread(threadId)
                            } label: {
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .padding(4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)

                    if index < runs.count - 1 {
                        Divider().background(Theme.border)
                    }
                }
            }
            .background(Theme.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Theme.border, lineWidth: 1)
            )
        }
    }

    private func toggleHistory() async {
        withAnimation(.easeOut(duration: 0.18)) {
            showHistory.toggle()
        }
        guard showHistory else { return }
        loadingRuns = true
        defer { loadingRuns = false }
        runs = await model.fetchAutomationRuns(id: automation.id)
    }

    private func handleRunNow() async {
        triggering = true
        defer { triggering = false }
        if let run = try? await model.triggerAutomation(automation), let threadId = run.threadId {
            onOpenThread(threadId)
        }
    }

    private func badge(_ text: String, background: Color, foreground: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
            .lineLimit(1)
    }

    @ViewBuilder
    private func statusBadge(_ status: AutomationStatus) -> some View {
        switch status {
        case .running:
            badge("Running", background: Theme.secondary, foreground: Theme.foreground)
        case .failed:
            badge("Failed", background: Color.red.opacity(0.22), foreground: Color.red)
        case .done:
            badge("Passed", background: Theme.success.opacity(0.22), foreground: Theme.success)
        }
    }

    @ViewBuilder
    private func runGlyph(_ status: AutomationStatus) -> some View {
        switch status {
        case .running:
            ProgressView()
                .controlSize(.mini)
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Theme.success)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Color.red)
        }
    }
}

private struct NewAutomationSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var projectId = ""
    @State private var runtimeId = ""
    @State private var triggerKind: AutomationTriggerKind = .webhook
    @State private var cron = "0 9 * * 1-5"
    @State private var prompt = ""
    @State private var busy = false
    @State private var errorMessage: String?
    @State private var createdWebhook: AutomationCreated?
    @State private var copied = false

    private var selectedProjectId: String {
        projectId.isEmpty ? (model.projects.first?.id ?? "") : projectId
    }

    private var selectedProject: Project? {
        model.projects.first { $0.id == selectedProjectId }
    }

    private var effectiveRuntimeId: String {
        if !runtimeId.isEmpty { return runtimeId }
        if let projectRuntime = selectedProject?.runtimeId { return projectRuntime }
        return model.runtimes.first?.id ?? ""
    }

    var body: some View {
        NavigationStack {
            if let created = createdWebhook {
                createdWebhookView(created)
            } else {
                formView
            }
        }
    }

    private var formView: some View {
        Form {
            Section("Details") {
                TextField("Name", text: $name)
                if !model.projects.isEmpty {
                    Picker("Project", selection: Binding(
                        get: { selectedProjectId },
                        set: { next in
                            projectId = next
                            runtimeId = ""
                        }
                    )) {
                        ForEach(model.projects) { project in
                            Text(project.name).tag(project.id)
                        }
                    }
                }
                if !model.runtimes.isEmpty {
                    Picker("Computer", selection: Binding(
                        get: { effectiveRuntimeId },
                        set: { runtimeId = $0 }
                    )) {
                        ForEach(model.runtimes) { runtime in
                            Text(runtime.name).tag(runtime.id)
                        }
                    }
                }
            }

            Section("Trigger") {
                Picker("Type", selection: $triggerKind) {
                    Text("Webhook").tag(AutomationTriggerKind.webhook)
                    Text("Schedule").tag(AutomationTriggerKind.schedule)
                }
                .pickerStyle(.segmented)

                if triggerKind == .schedule {
                    TextField("Cron (e.g. 0 9 * * 1-5)", text: $cron)
                        .font(.subheadline.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            Section("Prompt") {
                TextEditor(text: $prompt)
                    .frame(minHeight: 110)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.red)
                }
            }
        }
        .navigationTitle("New automation")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "Creating…" : "Create") {
                    Task { await submit() }
                }
                .disabled(
                    busy
                        || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || selectedProjectId.isEmpty
                        || effectiveRuntimeId.isEmpty
                )
            }
        }
    }

    private func createdWebhookView(_ created: AutomationCreated) -> some View {
        let base = model.server.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = created.webhookUrlPath ?? created.webhookPath ?? ""
        let address = "\(base)\(path)"

        return VStack(alignment: .leading, spacing: 16) {
            Text("\(created.name) is ready")
                .font(.title3.weight(.semibold))

            Text("Send JSON or text events to this URL to automatically spin up an engineering thread. This secret URL is shown only once.")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)

            Text(address)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )

            Button {
                UIPasteboard.general.string = address
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy webhook URL", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Spacer()

            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
        }
        .padding(20)
        .navigationTitle("Webhook URL")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() async {
        busy = true
        errorMessage = nil
        defer { busy = false }

        let input = CreateAutomationInput(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            projectId: selectedProjectId,
            runtimeId: effectiveRuntimeId,
            triggerKind: triggerKind,
            cron: triggerKind == .schedule ? cron.trimmingCharacters(in: .whitespacesAndNewlines) : nil,
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        do {
            let created = try await model.createAutomation(input)
            if created.triggerKind == .webhook, created.webhookUrlPath != nil || created.webhookPath != nil {
                createdWebhook = created
            } else {
                dismiss()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private func relativeDate(_ iso: String) -> String {
    let f1 = ISO8601DateFormatter()
    f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let f2 = ISO8601DateFormatter()
    f2.formatOptions = [.withInternetDateTime]
    guard let date = f1.date(from: iso) ?? f2.date(from: iso) else { return iso }
    let rel = RelativeDateTimeFormatter()
    rel.unitsStyle = .abbreviated
    return rel.localizedString(for: date, relativeTo: Date())
}
