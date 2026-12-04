import AvenKit
import SwiftUI

struct RuntimesSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var showingNewRuntime = false
    @State private var runtimeToRename: Runtime?
    @State private var runtimeForGithub: Runtime?
    @State private var runtimeToRotate: Runtime?
    @State private var runtimeToUpdate: Runtime?
    @State private var runtimeToRevoke: Runtime?
    @State private var updatingRuntimes: [String: (from: String?, at: Date)] = [:]
    @State private var errorMessage: String?

    private static let updateWaitSeconds: TimeInterval = 300

    private var visibleRuntimes: [Runtime] {
        model.runtimes.filter { !$0.isCloud && $0.parentRuntimeId == nil }
    }

    var body: some View {
        List {
            Section {
            } header: {
                Text(
                    "Computers that run agents in their own folders. A project runs on one, and only its owner can start threads on it. Share a thread to let teammates drive it; the control plane is always available as a built-in runner. A boat.dev runtime is a cloud computer started with an API key saved here."
                )
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .textCase(nil)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.destructive)
                        .listRowBackground(Theme.card)
                }
            }

            if !model.runtimesLoaded {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading runtimes…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            } else if visibleRuntimes.isEmpty {
                Section {
                    Text("No runtimes yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.vertical, 8)
                        .listRowBackground(Theme.card)
                }
            } else {
                ForEach(visibleRuntimes) { runtime in
                    Section {
                        RuntimeCardRow(
                            runtime: runtime,
                            canRename: model.canRenameRuntime(runtime),
                            ownedByMe: model.isRuntimeOwnedByMe(runtime),
                            canUpdate: model.canUpdateRuntimes,
                            isUpdating: updatingRuntimes[runtime.id] != nil,
                            onUpdate: { runtimeToUpdate = runtime },
                            onGithub: { runtimeForGithub = runtime },
                            onRename: { runtimeToRename = runtime },
                            onRotate: { runtimeToRotate = runtime },
                            onRevoke: { runtimeToRevoke = runtime }
                        )
                        .listRowBackground(Theme.card)
                    }
                }
            }
        }
        .themedScreen()
        .navigationTitle("Runtimes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingNewRuntime = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add runtime")
            }
        }
        .task {
            await refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled else { break }
                await refresh()
            }
        }
        .refreshable {
            await refresh()
        }
        .sheet(isPresented: $showingNewRuntime) {
            NewRuntimeSheet(
                serverURL: model.client?.baseURL.absoluteString ?? model.server,
                onCreate: { name in
                    let created = try await model.createRuntime(name: name)
                    errorMessage = nil
                    return created
                }
            )
        }
        .sheet(item: $runtimeToRename) { runtime in
            RenameRuntimeSheet(runtime: runtime) { newName in
                try await model.renameRuntime(runtime, name: newName)
                errorMessage = nil
            }
        }
        .sheet(item: $runtimeForGithub) { runtime in
            GithubRuntimeSheet(runtime: runtime) { mode in
                try await model.setRuntimeGithubMode(runtime, mode: mode)
                errorMessage = nil
            }
        }
        .sheet(item: $runtimeToRotate) { runtime in
            RotateRuntimeSheet(
                runtime: runtime,
                serverURL: model.client?.baseURL.absoluteString ?? model.server,
                onRotate: {
                    let rotated = try await model.rotateRuntime(runtime)
                    errorMessage = nil
                    return rotated
                }
            )
        }
        .confirmationDialog(
            "Update \(runtimeToUpdate?.name ?? "runtime")?",
            isPresented: Binding(
                get: { runtimeToUpdate != nil },
                set: { if !$0 { runtimeToUpdate = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = runtimeToUpdate {
                Button("Update") {
                    Task { await performUpdate(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                runtimeToUpdate = nil
            }
        } message: {
            if let target = runtimeToUpdate {
                let from = target.build ?? "its release"
                let to = target.updateTo ?? "latest"
                if target.isControlPlane {
                    Text(
                        "It goes from \(from) to \(to), and the server on that machine updates too: Aven is unavailable for a few seconds while it restarts. It will not update while a run is going on it."
                    )
                } else {
                    Text(
                        "It goes from \(from) to \(to), and restarts for a moment. It will not update while a run is going on it."
                    )
                }
            }
        }
        .confirmationDialog(
            "Revoke runtime?",
            isPresented: Binding(
                get: { runtimeToRevoke != nil },
                set: { if !$0 { runtimeToRevoke = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = runtimeToRevoke {
                Button("Revoke", role: .destructive) {
                    Task { await revoke(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                runtimeToRevoke = nil
            }
        } message: {
            if let target = runtimeToRevoke {
                Text(
                    "Remove \(target.name). Its token stops working immediately and any run on it ends."
                )
            }
        }
    }

    private func refresh() async {
        do {
            try await model.loadRuntimes()
            let now = Date()
            for (id, asked) in updatingRuntimes {
                guard let runtime = model.runtimes.first(where: { $0.id == id }) else {
                    updatingRuntimes.removeValue(forKey: id)
                    continue
                }
                if runtime.build != asked.from || runtime.updateTo == nil {
                    updatingRuntimes.removeValue(forKey: id)
                } else if now.timeIntervalSince(asked.at) >= Self.updateWaitSeconds {
                    updatingRuntimes.removeValue(forKey: id)
                    errorMessage = "Update for \(runtime.name) timed out."
                }
            }
            if errorMessage?.hasPrefix("Update for ") != true {
                errorMessage = nil
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performUpdate(_ runtime: Runtime) async {
        updatingRuntimes[runtime.id] = (from: runtime.build, at: Date())
        do {
            try await model.updateRuntime(runtime)
            errorMessage = nil
        } catch {
            updatingRuntimes.removeValue(forKey: runtime.id)
            errorMessage = error.localizedDescription
        }
    }

    private func revoke(_ runtime: Runtime) async {
        do {
            try await model.revokeRuntime(runtime)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct RuntimeCardRow: View {
    let runtime: Runtime
    let canRename: Bool
    let ownedByMe: Bool
    let canUpdate: Bool
    let isUpdating: Bool
    let onUpdate: () -> Void
    let onGithub: () -> Void
    let onRename: () -> Void
    let onRotate: () -> Void
    let onRevoke: () -> Void

    private var freshStats: RuntimeStats? {
        guard let stats = runtime.stats, !RuntimesFormatting.isStatsStale(stats) else {
            return nil
        }
        return stats
    }

    private var metrics: [MachineMetric] {
        guard let freshStats else { return [] }
        return RuntimesFormatting.machineMetrics(for: freshStats)
    }

    private var subtitleText: String {
        var parts: [String] = []
        parts.append(runtime.build.map { "v\($0)" } ?? "–")
        parts.append(RuntimesFormatting.timeAgo(runtime.lastSeenAt))
        if let stats = freshStats {
            let word = stats.sandboxes == 1 ? "sandbox" : "sandboxes"
            parts.append("\(stats.sandboxes) \(word) running")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Theme.muted)
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "server.rack")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(runtime.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Text(subtitleText)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(2)
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Circle()
                        .fill(runtime.online ? Theme.success : Theme.mutedForeground.opacity(0.5))
                        .frame(width: 6, height: 6)
                    Text(runtime.online ? "Online" : "Offline")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                }
            }

            RuntimeBadgeFlow(spacing: 6) {
                if runtime.host {
                    RuntimeBadgePill(text: "This computer")
                }

                RuntimeBadgePill(
                    text: runtime.githubMode == "person"
                        ? "GitHub: each person"
                        : "GitHub: this machine"
                )

                if runtime.ownerId == nil {
                    HStack(spacing: 4) {
                        Image(systemName: "server.rack")
                            .font(.caption2)
                        Text("Built in")
                            .font(.caption)
                    }
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.vertical, 4)
                }

                if runtime.updateTo != nil {
                    RuntimeBadgePill(text: "Update available")
                }
            }

            if hasActions {
                HStack(spacing: 8) {
                    if isUpdating {
                        Text("Updating…")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.mutedForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Theme.border, lineWidth: 1)
                            )
                    } else if canUpdate && runtime.online && runtime.updateTo != nil
                        && runtime.canUpdate
                    {
                        Button(action: onUpdate) {
                            Text("Update")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Theme.secondary)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.foreground)
                    }

                    Spacer(minLength: 0)

                    if canRename {
                        Button(action: onGithub) {
                            Image("github-mark")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 15, height: 15)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("GitHub of \(runtime.name)")

                        Button(action: onRename) {
                            Image(systemName: "pencil")
                                .font(.subheadline)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Rename \(runtime.name)")
                    }

                    if ownedByMe {
                        Button(action: onRotate) {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Rotate token for \(runtime.name)")

                        Button(role: .destructive, action: onRevoke) {
                            Image(systemName: "trash")
                                .font(.subheadline)
                                .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityLabel("Revoke \(runtime.name)")
                    }
                }
            }

            if !metrics.isEmpty {
                VStack(spacing: 0) {
                    Divider()
                        .overlay(Theme.border)
                        .padding(.bottom, 10)

                    ForEach(Array(metrics.enumerated()), id: \.element.id) { index, metric in
                        if index > 0 {
                            Divider()
                                .overlay(Theme.border)
                                .padding(.vertical, 10)
                        }
                        RuntimeMetricRow(metric: metric)
                    }
                }
            } else {
                Text(
                    runtime.online
                        ? "Waiting for the runner to report its load."
                        : "Offline: no load to show."
                )
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
            }
        }
        .padding(.vertical, 4)
    }

    private var hasActions: Bool {
        isUpdating
            || (canUpdate && runtime.online && runtime.updateTo != nil && runtime.canUpdate)
            || canRename
            || ownedByMe
    }
}

private struct RuntimeBadgePill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.secondary)
            .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct RuntimeMetricRow: View {
    let metric: MachineMetric

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(metric.short)
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.5)
                    .foregroundStyle(Theme.mutedForeground)

                if let percent = metric.percent {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text("\(percent)")
                            .font(.title3.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.foreground)
                        Text("%")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                } else {
                    Text("–")
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                }

                Text(metric.detail)
                    .font(.caption2)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            MetricRingView(percent: metric.percent, level: metric.level)
        }
    }
}

private struct MetricRingView: View {
    let percent: Int?
    let level: MeterLevel

    private var progress: Double {
        guard let percent else { return 0 }
        return min(1.0, max(0.0, Double(percent) / 100.0))
    }

    private var strokeColor: Color {
        switch level {
        case .low: Theme.meterLow
        case .busy: Theme.meterBusy
        case .high: Theme.destructive
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Theme.mutedForeground.opacity(0.2), lineWidth: 2.6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

private struct RuntimeBadgeFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0 && rowWidth + spacing + size.width > maxWidth {
                totalHeight += rowHeight + spacing
                maxRowWidth = max(maxRowWidth, rowWidth)
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = rowWidth == 0 ? size.width : rowWidth + spacing + size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        totalHeight += rowHeight
        maxRowWidth = max(maxRowWidth, rowWidth)
        return CGSize(width: maxRowWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

private struct NewRuntimeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let serverURL: String
    let onCreate: (String) async throws -> CreatedRuntime

    @State private var name = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var created: CreatedRuntime?

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let created {
                    CreatedRuntimeCommandView(
                        title: "Start \(created.runtime.name)",
                        description:
                            "Run this on the machine you want to use (macOS or Linux). It installs what is missing and keeps the runner running as a service. The token is shown once; if you lose it, revoke the runtime and add a new one.",
                        command: RuntimesFormatting.installCommand(
                            serverURL: serverURL,
                            token: created.token
                        ),
                        onDone: { dismiss() }
                    )
                } else {
                    Form {
                        Section {
                            TextField("my-laptop", text: $name)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .listRowBackground(Theme.card)
                        } header: {
                            Text("Name")
                        } footer: {
                            Text(
                                "A runtime is a machine that runs agents for this workspace. Everyone in the workspace can run threads on it, and those commands run as the user who starts it."
                            )
                            .foregroundStyle(Theme.mutedForeground)
                        }

                        if let errorMessage {
                            Section {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.destructive)
                                    .listRowBackground(Theme.card)
                            }
                        }
                    }
                    .themedScreen()
                    .navigationTitle("Add runtime")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                Task { await submit() }
                            } label: {
                                if isSubmitting {
                                    ProgressView()
                                } else {
                                    Text("Add runtime")
                                }
                            }
                            .disabled(trimmed.isEmpty || isSubmitting)
                        }
                    }
                }
            }
        }
    }

    private func submit() async {
        guard !trimmed.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            created = try await onCreate(trimmed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct RenameRuntimeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let runtime: Runtime
    let onSave: (String) async throws -> Void

    @State private var name: String
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    init(runtime: Runtime, onSave: @escaping (String) async throws -> Void) {
        self.runtime = runtime
        self.onSave = onSave
        _name = State(initialValue: runtime.name)
    }

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Runtime name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(Theme.card)
                } footer: {
                    Text(
                        "The name is only a label, shown wherever the runtime is listed or chosen. The runtime is not disconnected."
                    )
                    .foregroundStyle(Theme.mutedForeground)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.destructive)
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .themedScreen()
            .navigationTitle("Rename runtime")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(trimmed.isEmpty || trimmed == runtime.name || isSubmitting)
                }
            }
        }
    }

    private func submit() async {
        guard !trimmed.isEmpty, trimmed != runtime.name, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await onSave(trimmed)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct GithubRuntimeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let runtime: Runtime
    let onSave: (String) async throws -> Void

    @State private var mode: String
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    init(runtime: Runtime, onSave: @escaping (String) async throws -> Void) {
        self.runtime = runtime
        self.onSave = onSave
        _mode = State(initialValue: runtime.githubMode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Runs use", selection: $mode) {
                        Text("This machine's GitHub login").tag("machine")
                        Text("Each person's own account").tag("person")
                    }
                    .listRowBackground(Theme.card)
                } header: {
                    Text("Which GitHub the runs on this runner act as, for every project.")
                        .textCase(nil)
                        .foregroundStyle(Theme.mutedForeground)
                } footer: {
                    Text(RuntimesFormatting.githubModeNote(mode: mode, machine: runtime.github))
                        .foregroundStyle(Theme.mutedForeground)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.destructive)
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .themedScreen()
            .navigationTitle("GitHub on \(runtime.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Save")
                        }
                    }
                    .disabled(mode == runtime.githubMode || isSubmitting)
                }
            }
        }
    }

    private func submit() async {
        guard mode != runtime.githubMode, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await onSave(mode)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct RotateRuntimeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let runtime: Runtime
    let serverURL: String
    let onRotate: () async throws -> CreatedRuntime

    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var rotated: CreatedRuntime?

    var body: some View {
        NavigationStack {
            Group {
                if let rotated {
                    CreatedRuntimeCommandView(
                        title: "New token for \(runtime.name)",
                        description:
                            "The old token no longer works. Start the runtime with this command; it is shown once.",
                        command: RuntimesFormatting.installCommand(
                            serverURL: serverURL,
                            token: rotated.token
                        ),
                        onDone: { dismiss() }
                    )
                } else {
                    Form {
                        Section {
                            Text(
                                "The runtime is disconnected now, and any run on it ends. It can only reconnect with the new token."
                            )
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                            .listRowBackground(Theme.card)
                        }

                        if let errorMessage {
                            Section {
                                Text(errorMessage)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.destructive)
                                    .listRowBackground(Theme.card)
                            }
                        }
                    }
                    .themedScreen()
                    .navigationTitle("Rotate token for \(runtime.name)?")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { dismiss() }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                Task { await submit() }
                            } label: {
                                if isSubmitting {
                                    ProgressView()
                                } else {
                                    Text("Rotate token")
                                }
                            }
                            .disabled(isSubmitting)
                        }
                    }
                }
            }
        }
    }

    private func submit() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            rotated = try await onRotate()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CreatedRuntimeCommandView: View {
    let title: String
    let description: String
    let command: String
    let onDone: () -> Void

    @State private var copied = false
    @State private var copyResetTask: Task<Void, Never>?

    var body: some View {
        Form {
            Section {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.card)
            }

            Section {
                Text(command)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.foreground)
                    .textSelection(.enabled)
                    .listRowBackground(Theme.card)

                Button {
                    UIPasteboard.general.string = command
                    copied = true
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        try? await Task.sleep(for: .seconds(2))
                        guard !Task.isCancelled else { return }
                        copied = false
                    }
                } label: {
                    Label(
                        copied ? "Copied" : "Copy command",
                        systemImage: copied ? "checkmark" : "doc.on.doc"
                    )
                }
                .listRowBackground(Theme.card)
            } header: {
                Text("Runtime command")
            }
        }
        .themedScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone)
            }
        }
    }
}
