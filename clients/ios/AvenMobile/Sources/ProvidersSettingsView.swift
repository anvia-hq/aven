import AvenKit
import SwiftUI

struct ProvidersSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var openPanel: String?
    @State private var sheetTarget: SubscriptionSheetTarget?
    @State private var refetchingId: String?
    @State private var actionError: String?
    @State private var providerPendingDelete: ProviderSummary?

    private struct SubscriptionSheetTarget: Identifiable {
        let kind: String
        let provider: ProviderSummary?
        var id: String { "\(kind):\(provider?.id ?? "new")" }
    }

    private struct AvailableRow: Identifiable {
        let id: String
        let kind: String
        let preset: ProviderCatalog.Preset?
        let title: String
        let description: String
    }

    private var featuredKinds: [String] {
        ProviderCatalog.featuredKinds.filter(isOffered)
    }

    private var ownProviders: [ProviderSummary] {
        model.providers.filter { !$0.managed }
    }

    private var connectedListProviders: [ProviderSummary] {
        model.providers.filter { $0.managed || !featuredKinds.contains($0.kind) }
    }

    private var availableRows: [AvailableRow] {
        let availableKinds = ProviderCatalog.allKinds.filter { kind in
            isOffered(kind)
                && (ProviderCatalog.manyKinds.contains(kind)
                    || !ownProviders.contains { $0.kind == kind })
        }
        let nonFeatured = availableKinds.filter { !featuredKinds.contains($0) }
        let takenPresets = Set(ownProviders.compactMap { ProviderCatalog.preset(of: $0)?.id })
        let openPresets = ProviderCatalog.presets.filter { !takenPresets.contains($0.id) }

        var rows: [AvailableRow] = []
        for kind in nonFeatured where kind != "openai-compatible" {
            rows.append(
                AvailableRow(
                    id: kind,
                    kind: kind,
                    preset: nil,
                    title: ProviderCatalog.label(for: kind),
                    description: ProviderCatalog.description(for: kind)
                )
            )
        }
        for preset in openPresets {
            rows.append(
                AvailableRow(
                    id: preset.id,
                    kind: "openai-compatible",
                    preset: preset,
                    title: preset.name,
                    description: preset.description
                )
            )
        }
        if nonFeatured.contains("openai-compatible") {
            rows.append(
                AvailableRow(
                    id: "openai-compatible",
                    kind: "openai-compatible",
                    preset: nil,
                    title: ProviderCatalog.label(for: "openai-compatible"),
                    description: ProviderCatalog.description(for: "openai-compatible")
                )
            )
        }
        return rows
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var needle: String {
        trimmedQuery.lowercased()
    }

    private var matchingConnected: [ProviderSummary] {
        guard !needle.isEmpty else { return connectedListProviders }
        return connectedListProviders.filter { provider in
            let haystack = [
                provider.name,
                ProviderCatalog.label(for: provider.kind),
                provider.baseUrl ?? "",
                provider.modelId ?? "",
            ]
            .joined(separator: " ")
            .lowercased()
            return haystack.contains(needle)
        }
    }

    private var matchingAvailable: [AvailableRow] {
        guard !needle.isEmpty else { return availableRows }
        return availableRows.filter { row in
            "\(row.title) \(row.description)".lowercased().contains(needle)
        }
    }

    private var totalRows: Int {
        connectedListProviders.count + availableRows.count
    }

    private func isOffered(_ kind: String) -> Bool {
        switch kind {
        case "claude-subscription":
            return model.platformConfig?.claudeBackend ?? true
        case "codex-subscription":
            return model.platformConfig?.codexBackend ?? true
        default:
            return true
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(
                    "The models your threads run on. They belong to you, not to a workspace; the default one is used when you send a message."
                )
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)

                if let actionError {
                    HStack(spacing: 8) {
                        Image("myna-danger-triangle")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                        Text(actionError)
                            .font(.caption)
                        Spacer()
                        Button {
                            self.actionError = nil
                        } label: {
                            Image("myna-x")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 14, height: 14)
                        }
                    }
                    .foregroundStyle(Theme.destructive)
                    .padding(12)
                    .background(Theme.destructive.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }

                if !model.providersLoaded && model.providers.isEmpty {
                    loadingSkeleton
                } else {
                    if !featuredKinds.isEmpty {
                        subscriptionPlansSection
                    }
                    modelProvidersSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbarBackground(Theme.background, for: .navigationBar)
        .refreshable { await model.refresh() }
        .navigationTitle("Providers")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $sheetTarget) { target in
            SubscriptionProviderSheet(kind: target.kind, provider: target.provider)
        }
        .confirmationDialog(
            "Remove \(providerPendingDelete?.name ?? "provider")?",
            isPresented: Binding(
                get: { providerPendingDelete != nil },
                set: { if !$0 { providerPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let target = providerPendingDelete {
                    providerPendingDelete = nil
                    Task { await remove(target) }
                }
            }
            Button("Cancel", role: .cancel) { providerPendingDelete = nil }
        }
    }

    private var loadingSkeleton: some View {
        VStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.card)
                    .frame(height: 84)
            }
        }
    }

    private var subscriptionPlansSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Subscription plans")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Text("Run threads on Claude's or Codex's own agent, with the plan or key you already have.")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
            }

            VStack(spacing: 12) {
                ForEach(featuredKinds, id: \.self) { kind in
                    let provider = ownProviders.first { $0.kind == kind }
                    SubscriptionHighlightCard(
                        kind: kind,
                        provider: provider,
                        modelLabel: provider.flatMap { model.modelLabel(for: $0) },
                        isRefetching: provider != nil && refetchingId == provider?.id,
                        onSetup: {
                            sheetTarget = SubscriptionSheetTarget(kind: kind, provider: nil)
                        },
                        onEdit: {
                            if let provider {
                                sheetTarget = SubscriptionSheetTarget(kind: kind, provider: provider)
                            }
                        },
                        onMakeDefault: {
                            if let provider {
                                Task { await makeDefault(provider) }
                            }
                        },
                        onRefetch: {
                            if let provider {
                                Task { await refetch(provider) }
                            }
                        },
                        onRemove: {
                            providerPendingDelete = provider
                        }
                    )
                }
            }
        }
    }

    private var modelProvidersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Model providers")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Text("Keys are encrypted and never shown again. They follow you across workspaces.")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
            }

            if totalRows > 5 {
                HStack(spacing: 8) {
                    Image("myna-search")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Theme.mutedForeground)
                    TextField("Search providers", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(Theme.foreground)
                    if !query.isEmpty {
                        Button {
                            query = ""
                        } label: {
                            Image("myna-x-circle")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 16, height: 16)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }

            VStack(spacing: 0) {
                ForEach(Array(matchingConnected.enumerated()), id: \.element.id) { index, provider in
                    if index > 0 {
                        Divider().background(Theme.border)
                    }
                    if provider.managed {
                        managedRow(provider)
                    } else {
                        let panelId = "connected:\(provider.id)"
                        ProviderAccordionRow(
                            kind: provider.kind,
                            provider: provider,
                            preset: ProviderCatalog.preset(of: provider),
                            title: provider.name,
                            subtitle: model.modelLabel(for: provider),
                            isManaged: false,
                            isSubscription: ProviderCatalog.isSubscription(provider.kind),
                            isDefault: provider.isDefault,
                            isConfigured: true,
                            triggerLabel: "Edit",
                            isOpen: openPanel == panelId,
                            onToggle: { togglePanel(panelId) },
                            onClose: { closePanel(panelId) },
                            onMakeDefault: provider.isDefault
                                ? nil
                                : { Task { await makeDefault(provider) } },
                            onRequestDelete: { providerPendingDelete = provider }
                        )
                    }
                }

                ForEach(Array(matchingAvailable.enumerated()), id: \.element.id) { index, row in
                    if index > 0 || !matchingConnected.isEmpty {
                        Divider().background(Theme.border)
                    }
                    let panelId = "add:\(row.id)"
                    ProviderAccordionRow(
                        kind: row.kind,
                        provider: nil,
                        preset: row.preset,
                        title: row.title,
                        subtitle: row.description,
                        isManaged: false,
                        isSubscription: false,
                        isDefault: false,
                        isConfigured: false,
                        triggerLabel: "Set up",
                        isOpen: openPanel == panelId,
                        onToggle: { togglePanel(panelId) },
                        onClose: { closePanel(panelId) },
                        onMakeDefault: nil,
                        onRequestDelete: nil
                    )
                }

                if !needle.isEmpty && matchingConnected.isEmpty && matchingAvailable.isEmpty {
                    Text("No provider matches “\(trimmedQuery)”.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
            .background(Theme.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private func managedRow(_ provider: ProviderSummary) -> some View {
        HStack(spacing: 12) {
            ProviderIconTile(kind: provider.kind, baseUrl: provider.baseUrl, size: .small)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(provider.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    ProviderBadge(text: "Managed", style: .secondary)
                    if ProviderCatalog.isSubscription(provider.kind) {
                        ProviderBadge(text: "Subscription", style: .outline)
                    }
                    if provider.isDefault {
                        ProviderBadge(text: "Default", style: .secondary)
                    }
                }
                if let subtitle = model.modelLabel(for: provider), !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ProviderBadge(text: "Configured", style: .success)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func togglePanel(_ id: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            openPanel = (openPanel == id) ? nil : id
        }
    }

    private func closePanel(_ id: String) {
        if openPanel == id {
            withAnimation(.easeOut(duration: 0.2)) {
                openPanel = nil
            }
        }
    }

    private func makeDefault(_ provider: ProviderSummary) async {
        actionError = nil
        do {
            try await model.makeDefaultProvider(provider)
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func remove(_ provider: ProviderSummary) async {
        actionError = nil
        do {
            try await model.removeProvider(provider)
            closePanel("connected:\(provider.id)")
        } catch {
            actionError = error.localizedDescription
        }
    }

    private func refetch(_ provider: ProviderSummary) async {
        actionError = nil
        refetchingId = provider.id
        defer { refetchingId = nil }
        do {
            _ = try await model.refetchProviderModels(provider)
        } catch {
            actionError = error.localizedDescription
        }
    }
}

private struct SubscriptionHighlightCard: View {
    let kind: String
    let provider: ProviderSummary?
    let modelLabel: String?
    let isRefetching: Bool
    let onSetup: () -> Void
    let onEdit: () -> Void
    let onMakeDefault: () -> Void
    let onRefetch: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProviderIconTile(kind: kind, baseUrl: provider?.baseUrl, size: .large)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(ProviderCatalog.label(for: kind))
                            .font(.headline)
                            .foregroundStyle(Theme.foreground)
                        if provider != nil {
                            ProviderBadge(text: "Connected", style: .success)
                        }
                        if provider?.isDefault == true {
                            ProviderBadge(text: "Default", style: .secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            Text(ProviderCatalog.description(for: kind))
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)

            if provider != nil {
                Divider().background(Theme.border)
                VStack(alignment: .leading, spacing: 10) {
                    if let modelLabel, !modelLabel.isEmpty {
                        Text(modelLabel)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                    }
                    HStack(spacing: 6) {
                        Button(action: onRefetch) {
                            Text(isRefetching ? "Fetching…" : "Refetch models")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 6))
                        .disabled(isRefetching)

                        if provider?.isDefault == false {
                            Button(action: onMakeDefault) {
                                Text("Make default")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.foreground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 6))
                        }

                        Button(action: onEdit) {
                            Text("Edit")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Theme.border, lineWidth: 1)
                        )

                        Spacer(minLength: 0)

                        Button(action: onRemove) {
                            Image(systemName: "trash")
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.mutedForeground)
                                .padding(6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(provider?.name ?? "provider")")
                    }
                }
            } else {
                Button(action: onSetup) {
                    Text("Set up")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.primaryForeground)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Theme.border, lineWidth: 1)
        )
    }
}

private struct ProviderAccordionRow: View {
    let kind: String
    let provider: ProviderSummary?
    let preset: ProviderCatalog.Preset?
    let title: String
    let subtitle: String?
    let isManaged: Bool
    let isSubscription: Bool
    let isDefault: Bool
    let isConfigured: Bool
    let triggerLabel: String
    let isOpen: Bool
    let onToggle: () -> Void
    let onClose: () -> Void
    let onMakeDefault: (() -> Void)?
    let onRequestDelete: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ProviderIconTile(
                    kind: kind,
                    baseUrl: provider?.baseUrl,
                    presetId: preset?.id,
                    size: .small
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        if isManaged {
                            ProviderBadge(text: "Managed", style: .secondary)
                        }
                        if isSubscription {
                            ProviderBadge(text: "Subscription", style: .outline)
                        }
                        if isDefault {
                            ProviderBadge(text: "Default", style: .secondary)
                        }
                    }
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(isConfigured ? .caption.monospaced() : .caption)
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(isConfigured ? 1 : 2)
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if let onMakeDefault {
                        Button(action: onMakeDefault) {
                            Text("Make default")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Theme.foreground)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Theme.secondary, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                    }

                    if isConfigured {
                        ProviderBadge(text: "Configured", style: .success)
                    }

                    Button(action: onToggle) {
                        HStack(spacing: 3) {
                            Text(triggerLabel)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                                .rotationEffect(.degrees(isOpen ? 180 : 0))
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(isOpen ? Theme.muted.opacity(0.6) : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggle)

            if isOpen {
                Divider().background(Theme.border)
                ProviderFormBody(
                    kind: kind,
                    provider: provider,
                    preset: preset,
                    onDone: onClose,
                    onRequestDelete: onRequestDelete
                )
                .padding(14)
                .background(Theme.background.opacity(0.6))
            }
        }
    }
}

private struct ProviderFormBody: View {
    @Environment(AppModel.self) private var model

    let kind: String
    let provider: ProviderSummary?
    let preset: ProviderCatalog.Preset?
    let onDone: () -> Void
    let onRequestDelete: (() -> Void)?

    @State private var name = ""
    @State private var baseUrl = ""
    @State private var region = ""
    @State private var project = ""
    @State private var location = "global"
    @State private var apiKey = ""
    @State private var showKey = false
    @State private var modelId = ""
    @State private var models: [String] = []
    @State private var labels: [String: String] = [:]
    @State private var modelsStatus: ModelsStatus = .idle
    @State private var modelsError: String?
    @State private var submitError: String?
    @State private var isSubmitting = false
    @State private var isRefetching = false
    @State private var loadTask: Task<Void, Never>?

    private enum ModelsStatus {
        case idle, loading, ready, error
    }

    private var editing: Bool { provider != nil }
    private var compatible: Bool { kind == "openai-compatible" }
    private var azure: Bool { kind == "azure" }
    private var bedrock: Bool { kind == "bedrock" }
    private var vertex: Bool { kind == "vertex" }
    private var subscription: Bool { ProviderCatalog.isSubscription(kind) }
    private var modelRequired: Bool { compatible || bedrock || azure || vertex }
    private var keyOptional: Bool { compatible && preset?.needsKey != true }

    private var keyLabel: String {
        if vertex { return "Credential" }
        if subscription { return kind == "claude-subscription" ? "Setup token" : "API key" }
        return keyOptional ? "API key (optional)" : "API key"
    }

    private var keyPlaceholder: String {
        if editing, let hint = provider?.keyHint {
            return "Leave blank to keep …\(hint)"
        }
        return preset?.keyPlaceholder ?? ProviderCatalog.keyPlaceholders[kind] ?? ""
    }

    private var waitingText: String {
        if let preset {
            return preset.needsKey ? "Enter your API key to load models" : "Loading models…"
        }
        return ProviderCatalog.modelWaiting[kind] ?? "Enter credentials to load models"
    }

    private var resolvedBaseUrl: String? {
        if bedrock {
            let trimmed = region.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : ProviderCatalog.bedrockBaseUrl(region: trimmed)
        }
        if vertex {
            let p = project.trimmingCharacters(in: .whitespacesAndNewlines)
            let l = location.trimmingCharacters(in: .whitespacesAndNewlines)
            return (p.isEmpty || l.isEmpty) ? nil : ProviderCatalog.vertexBaseUrl(project: p, location: l)
        }
        if let preset { return preset.baseUrl }
        if compatible || azure {
            let trimmed = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private var canSubmit: Bool {
        if isSubmitting { return false }
        if (modelRequired || subscription) && modelId.isEmpty { return false }
        if !editing && (!compatible || preset?.needsKey == true) {
            if apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        }
        if (compatible && preset == nil) || azure {
            if baseUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        }
        if bedrock && region.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if vertex
            && (project.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        {
            return false
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if (compatible && preset == nil) || bedrock || vertex {
                fieldBlock(label: "Name") {
                    TextField(ProviderCatalog.label(for: kind), text: $name)
                        .textInputAutocapitalization(.words)
                }
            }

            if (compatible && preset == nil) || azure {
                fieldBlock(label: azure ? "Resource URL" : "Base URL") {
                    TextField(
                        azure ? "https://my-resource.openai.azure.com" : "http://localhost:11434/v1",
                        text: $baseUrl
                    )
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                }
            }

            if bedrock {
                fieldBlock(label: "Region") {
                    TextField("us-east-1", text: $region)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            if vertex {
                fieldBlock(label: "Project ID") {
                    TextField("my-project-123", text: $project)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                fieldBlock(label: "Location") {
                    TextField("global", text: $location)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            if kind == "claude-subscription" {
                Text(
                    "Run `claude setup-token` on your own computer and sign in: it prints a token that starts with sk-ant-oat01-. You need Claude Code and a Claude Pro or Max subscription. Every thread you start on it uses this token."
                )
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
            }

            fieldBlock(label: keyLabel) {
                HStack(spacing: 8) {
                    Group {
                        if showKey {
                            TextField(keyPlaceholder, text: $apiKey)
                        } else {
                            SecureField(keyPlaceholder, text: $apiKey)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button {
                        showKey.toggle()
                    } label: {
                        Image(systemName: showKey ? "eye.slash" : "eye")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showKey ? "Hide value" : "Reveal value")
                }
            }

            modelPickerField

            if let submitError {
                Text(submitError)
                    .font(.caption)
                    .foregroundStyle(Theme.destructive)
            }

            HStack(spacing: 8) {
                if let provider {
                    Button {
                        Task { await refetchSaved(provider) }
                    } label: {
                        Label(
                            isRefetching ? "Fetching…" : "Refetch models",
                            systemImage: "arrow.clockwise"
                        )
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.foreground)
                    .disabled(isRefetching)

                    if let onRequestDelete {
                        Button(role: .destructive, action: onRequestDelete) {
                            Label("Remove", systemImage: "trash")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.destructive)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)

                Button("Cancel", action: onDone)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)

                Button {
                    Task { await submit() }
                } label: {
                    Text(isSubmitting ? "Saving…" : (editing ? "Save changes" : "Add provider"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.primaryForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            canSubmit ? Theme.primary : Theme.primary.opacity(0.4),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
            }
            .padding(.top, 4)
        }
        .onAppear { populateInitial() }
        .onDisappear { loadTask?.cancel() }
        .onChange(of: apiKey) { _, _ in scheduleLoad() }
        .onChange(of: baseUrl) { _, _ in scheduleLoad() }
        .onChange(of: region) { _, _ in scheduleLoad() }
        .onChange(of: project) { _, _ in scheduleLoad() }
        .onChange(of: location) { _, _ in scheduleLoad() }
    }

    private var modelPickerField: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(azure ? "Deployment" : "Model")
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.mutedForeground)

            Menu {
                ForEach(models, id: \.self) { id in
                    Button {
                        modelId = id
                    } label: {
                        HStack {
                            Text(labels[id] ?? id)
                            if modelId == id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack {
                    Text(modelDisplayText)
                        .font(.subheadline)
                        .foregroundStyle(models.isEmpty ? Theme.mutedForeground : Theme.foreground)
                        .lineLimit(1)
                    Spacer()
                    if modelsStatus == .loading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Theme.input, lineWidth: 1)
                )
            }
            .disabled(models.isEmpty)

            if modelsStatus == .error, let modelsError {
                Text(modelsError)
                    .font(.caption)
                    .foregroundStyle(Theme.destructive)
            }
        }
    }

    private var modelDisplayText: String {
        if modelsStatus == .loading && models.isEmpty { return "Loading models…" }
        if !modelId.isEmpty { return labels[modelId] ?? modelId }
        if modelsStatus == .error { return modelsError ?? "Could not load models" }
        return waitingText
    }

    private func fieldBlock<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.mutedForeground)
            content()
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Theme.input, lineWidth: 1)
                )
        }
    }

    private func populateInitial() {
        name = provider?.name ?? ""
        baseUrl = provider?.baseUrl ?? ""
        region = ProviderCatalog.bedrockRegion(of: provider?.baseUrl) ?? ""
        if let parts = ProviderCatalog.vertexParts(of: provider?.baseUrl) {
            project = parts.project
            location = parts.location
        } else {
            location = "global"
        }
        modelId = provider?.modelId ?? ""
        if let existing = provider?.modelId, !existing.isEmpty {
            models = [existing]
        }
        loadTask?.cancel()
        loadTask = Task { await loadModelsNow() }
    }

    private func scheduleLoad() {
        loadTask?.cancel()
        loadTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await loadModelsNow()
        }
    }

    private func loadModelsNow() async {
        guard let client = model.client else { return }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyValue = trimmedKey.isEmpty ? nil : trimmedKey
        let saved = provider != nil && keyValue == nil
        let keyless = compatible && preset?.needsKey != true
        let needsBaseUrl = compatible || azure || bedrock || vertex
        let ready =
            subscription
            || saved
            || ((keyValue != nil || keyless) && (resolvedBaseUrl != nil || !needsBaseUrl))

        guard ready else {
            modelsStatus = .idle
            modelsError = nil
            return
        }

        modelsStatus = .loading
        modelsError = nil
        do {
            if saved, let provider {
                let listed = try await model.refetchProviderModels(provider)
                guard !Task.isCancelled else { return }
                applyModels(listed.models, labels: listed.labels)
            } else {
                let listed = try await client.listProviderModels(
                    kind: kind,
                    apiKey: keyValue,
                    baseUrl: resolvedBaseUrl
                )
                guard !Task.isCancelled else { return }
                applyModels(listed.models, labels: listed.labels)
            }
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                return
            }
            modelsStatus = .error
            modelsError = error.localizedDescription
        }
    }

    private func applyModels(_ incoming: [String], labels incomingLabels: [String: String]?) {
        var merged = Set(incoming)
        if let existing = provider?.modelId, !existing.isEmpty {
            merged.insert(existing)
        }
        let sorted = merged.sorted()
        models = sorted
        labels = incomingLabels ?? [:]
        if sorted.isEmpty {
            modelsStatus = .error
            modelsError = "No models found"
        } else {
            modelsStatus = .ready
            modelsError = nil
            if !sorted.contains(modelId) {
                modelId = sorted[0]
            }
        }
    }

    private func refetchSaved(_ provider: ProviderSummary) async {
        isRefetching = true
        defer { isRefetching = false }
        do {
            let listed = try await model.refetchProviderModels(provider)
            applyModels(listed.models, labels: listed.labels)
        } catch {
            submitError = error.localizedDescription
        }
    }

    private func submit() async {
        guard let client = model.client else { return }
        submitError = nil
        isSubmitting = true
        defer { isSubmitting = false }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName =
            trimmedName.isEmpty
            ? (provider?.name ?? preset?.name ?? ProviderCatalog.label(for: kind))
            : trimmedName
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalKey = trimmedKey.isEmpty ? nil : trimmedKey
        let chosenModel = modelId.isEmpty ? nil : modelId

        do {
            if let provider {
                _ = try await client.updateProvider(
                    id: provider.id,
                    name: finalName,
                    apiKey: finalKey,
                    baseUrl: resolvedBaseUrl,
                    modelId: chosenModel
                )
            } else {
                _ = try await client.createProvider(
                    kind: kind,
                    name: finalName,
                    apiKey: finalKey,
                    baseUrl: resolvedBaseUrl,
                    modelId: chosenModel
                )
            }
            await model.refresh()
            onDone()
        } catch {
            submitError = error.localizedDescription
        }
    }
}

private struct SubscriptionProviderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model

    let kind: String
    let provider: ProviderSummary?

    @State private var codexCode: CodexDeviceCode?
    @State private var codexStarting = false
    @State private var codexError: String?
    @State private var codexPollTask: Task<Void, Never>?
    @State private var codexModelId = ""
    @State private var codexModels: [String] = []
    @State private var codexLabels: [String: String] = [:]
    @State private var codexSaving = false

    private var isCodex: Bool { kind == "codex-subscription" }
    private var editing: Bool { provider != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Keys are encrypted and never shown again. They follow you across workspaces.")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)

                    if isCodex {
                        codexContent
                    } else {
                        ProviderFormBody(
                            kind: kind,
                            provider: provider,
                            preset: nil,
                            onDone: { dismiss() },
                            onRequestDelete: nil
                        )
                    }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .toolbarBackground(Theme.background, for: .navigationBar)
            .navigationTitle("\(editing ? "Edit" : "Set up") \(ProviderCatalog.label(for: kind))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        codexPollTask?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            if isCodex {
                codexModelId = provider?.modelId ?? ""
                Task { await loadCodexModels() }
            }
        }
        .onDisappear { codexPollTask?.cancel() }
    }

    private var codexContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let code = codexCode {
                VStack(alignment: .leading, spacing: 12) {
                    if let url = URL(string: code.verificationUrl) {
                        Link(destination: url) {
                            Text("1. Open \(code.verificationUrl) and sign in to ChatGPT.")
                                .font(.subheadline)
                                .underline()
                                .foregroundStyle(Theme.foreground)
                        }
                    } else {
                        Text("1. Open \(code.verificationUrl) and sign in to ChatGPT.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground)
                    }

                    Text("2. Enter this one-time code (it expires in 15 minutes):")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)

                    Button {
                        UIPasteboard.general.string = code.userCode
                    } label: {
                        Text(code.userCode)
                            .font(.title3.monospaced().weight(.semibold))
                            .tracking(3)
                            .foregroundStyle(Theme.foreground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.muted, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    Text("Waiting for you to approve. Continue only if you started this sign-in here. Tap code to copy.")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)

                    Button("Cancel") {
                        codexPollTask?.cancel()
                        codexCode = nil
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border, lineWidth: 1))
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border, lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        "Sign in with your ChatGPT account (Plus, Pro, Business or Enterprise) to use your Codex subscription. Aven keeps the sign-in encrypted and renews it when Codex refreshes it."
                    )
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)

                    Button {
                        Task { await startCodexSignIn() }
                    } label: {
                        Text(
                            codexStarting
                                ? "Getting a code…"
                                : (editing ? "Sign in again with ChatGPT" : "Sign in with ChatGPT")
                        )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.primaryForeground)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(codexStarting)

                    if let codexError {
                        Text(codexError)
                            .font(.caption)
                            .foregroundStyle(Theme.destructive)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Model")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground)
                Menu {
                    ForEach(codexModels, id: \.self) { id in
                        Button {
                            codexModelId = id
                        } label: {
                            HStack {
                                Text(codexLabels[id] ?? id)
                                if codexModelId == id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text(
                            codexModelId.isEmpty
                                ? "The models your ChatGPT plan runs"
                                : (codexLabels[codexModelId] ?? codexModelId)
                        )
                        .font(.subheadline)
                        .foregroundStyle(
                            codexModels.isEmpty ? Theme.mutedForeground : Theme.foreground)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 9)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.input, lineWidth: 1))
                }
                .disabled(codexModels.isEmpty)
            }

            if editing {
                HStack {
                    Spacer()
                    Button {
                        Task { await saveCodexModel() }
                    } label: {
                        Text(codexSaving ? "Saving…" : "Save changes")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.primaryForeground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(codexSaving || codexModelId.isEmpty)
                }
            }
        }
    }

    private func loadCodexModels() async {
        guard let client = model.client else { return }
        if let listed = try? await client.listProviderModels(kind: "codex-subscription") {
            codexModels = listed.models.sorted()
            codexLabels = listed.labels ?? [:]
            if codexModelId.isEmpty, let first = codexModels.first {
                codexModelId = first
            }
        }
    }

    private func startCodexSignIn() async {
        guard let client = model.client else { return }
        codexError = nil
        codexStarting = true
        defer { codexStarting = false }

        do {
            let code = try await client.startCodexDevice()
            codexCode = code
            codexPollTask?.cancel()
            codexPollTask = Task {
                let interval = max(code.intervalSeconds, 2)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(interval))
                    if Task.isCancelled { break }
                    do {
                        let polled = try await client.pollCodexDevice(
                            deviceAuthId: code.deviceAuthId,
                            userCode: code.userCode,
                            providerId: provider?.id,
                            modelId: codexModelId.isEmpty ? nil : codexModelId
                        )
                        guard !Task.isCancelled else { return }
                        if polled.status == "done" {
                            await model.refresh()
                            dismiss()
                            return
                        }
                    } catch {
                        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                            return
                        }
                        codexCode = nil
                        codexError = error.localizedDescription
                        return
                    }
                }
            }
        } catch {
            codexError = error.localizedDescription
        }
    }

    private func saveCodexModel() async {
        guard let client = model.client, let provider else { return }
        codexSaving = true
        defer { codexSaving = false }
        do {
            _ = try await client.updateProvider(id: provider.id, modelId: codexModelId)
            await model.refresh()
            dismiss()
        } catch {
            codexError = error.localizedDescription
        }
    }
}

struct ProviderLogoImage: View {
    let kind: String
    var baseUrl: String? = nil
    var presetId: String? = nil
    var size: CGFloat = 16

    private var assetName: String? {
        let effectivePreset =
            presetId ?? ProviderCatalog.preset(kind: kind, baseUrl: baseUrl)?.id

        if let effectivePreset {
            switch effectivePreset {
            case "openrouter": return "provider-openrouter"
            case "groq": return "provider-groq"
            case "deepseek": return "provider-deepseek"
            case "mistral": return "provider-mistral"
            case "xai": return "provider-xai"
            case "alibaba": return "provider-alibaba"
            case "opencode-go": return "provider-opencode"
            case "moonshot": return "provider-moonshot"
            case "zai": return "provider-zai"
            case "ollama": return "provider-ollama"
            default: return nil
            }
        }

        switch kind {
        case "openai", "codex-subscription": return "provider-openai"
        case "anthropic", "claude-subscription": return "provider-claude"
        case "gemini": return "provider-gemini"
        case "bedrock": return "provider-bedrock"
        case "vertex": return "provider-vertex"
        case "azure": return "provider-azure"
        default: return nil
        }
    }

    var body: some View {
        if let assetName {
            Image(assetName)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Theme.foreground)
        } else {
            PlugConnectedIcon()
                .stroke(
                    Theme.foreground,
                    style: StrokeStyle(
                        lineWidth: max(1.25, size * (2.0 / 24.0)),
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
                .frame(width: size, height: size)
        }
    }
}

private struct PlugConnectedIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24.0
        let ox = (rect.width - 24.0 * s) / 2.0
        let oy = (rect.height - 24.0 * s) / 2.0
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: ox + x * s, y: oy + y * s)
        }

        var p = Path()
        p.move(to: pt(7, 12))
        p.addLine(to: pt(12, 17))
        p.addLine(to: pt(10.5, 18.5))
        p.addArc(
            center: pt(8, 16),
            radius: 3.536 * s,
            startAngle: .degrees(45),
            endAngle: .degrees(225),
            clockwise: false
        )
        p.closeSubpath()

        p.move(to: pt(17, 12))
        p.addLine(to: pt(12, 7))
        p.addLine(to: pt(13.5, 5.5))
        p.addArc(
            center: pt(16, 8),
            radius: 3.536 * s,
            startAngle: .degrees(225),
            endAngle: .degrees(45),
            clockwise: false
        )
        p.closeSubpath()

        p.move(to: pt(3, 21))
        p.addLine(to: pt(5.5, 18.5))

        p.move(to: pt(18.5, 5.5))
        p.addLine(to: pt(21, 3))

        p.move(to: pt(10, 11))
        p.addLine(to: pt(8, 13))

        p.move(to: pt(13, 14))
        p.addLine(to: pt(11, 16))
        return p
    }
}

struct ProviderIconTile: View {
    enum Size {
        case small, large

        var dimension: CGFloat { self == .large ? 48 : 36 }
        var iconSize: CGFloat { self == .large ? 28 : 16 }
    }

    let kind: String
    var baseUrl: String? = nil
    var presetId: String? = nil
    let size: Size

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Theme.muted)
            ProviderLogoImage(
                kind: kind,
                baseUrl: baseUrl,
                presetId: presetId,
                size: size.iconSize
            )
        }
        .frame(width: size.dimension, height: size.dimension)
    }
}

private struct ProviderBadge: View {
    enum Style {
        case success, secondary, outline
    }

    let text: String
    let style: Style

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(background, in: Capsule())
            .overlay {
                if style == .outline {
                    Capsule().stroke(Theme.border, lineWidth: 1)
                }
            }
    }

    private var foreground: Color {
        switch style {
        case .success: Theme.primaryForeground
        case .secondary, .outline: Theme.foreground
        }
    }

    private var background: Color {
        switch style {
        case .success: Theme.success
        case .secondary: Theme.secondary
        case .outline: Color.clear
        }
    }
}
