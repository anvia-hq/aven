import AvenKit
import SwiftUI

struct NewThreadSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var initialProjectId: String?
    var onCreated: (ThreadSummary) -> Void

    @State private var selectedProjectId = ""
    @State private var selectedModelKey = ""
    @State private var selectedEffort = ""
    @State private var showModelPicker = false
    @State private var prompt = ""
    @State private var starting = false
    @State private var errorMessage: String?

    private var selectedChoice: (providerId: String?, modelId: String?) {
        guard !selectedModelKey.isEmpty else { return (nil, nil) }
        let parts = selectedModelKey.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        let providerId = parts.first.map(String.init)
        let modelId = parts.count > 1 ? String(parts[1]) : ""
        return (
            providerId?.isEmpty == false ? providerId : nil,
            modelId.isEmpty ? nil : modelId
        )
    }

    private var effectiveProvider: ProviderSummary? {
        if let providerId = selectedChoice.providerId {
            return model.providers.first { $0.id == providerId }
        }
        return model.providers.first(where: { $0.isDefault }) ?? model.providers.first
    }

    private var effectiveModelId: String? {
        selectedChoice.modelId ?? effectiveProvider?.modelId
    }

    private var effortOptions: [String] {
        guard let provider = effectiveProvider, let modelId = effectiveModelId else { return [] }
        let options = model.providerModels[provider.id]?.efforts?[modelId]?.options ?? []
        return options.count > 1 ? options : []
    }

    private var effortFallback: String? {
        guard let provider = effectiveProvider, let modelId = effectiveModelId else { return nil }
        let control = model.providerModels[provider.id]?.efforts?[modelId]
        return control?.defaultValue
            ?? (effortOptions.contains("medium") ? "medium" : effortOptions.first)
    }

    private var activeEffort: String? {
        guard !effortOptions.isEmpty else { return nil }
        if !selectedEffort.isEmpty, effortOptions.contains(selectedEffort) {
            return selectedEffort
        }
        return effortFallback
    }

    private var selectedModelDisplayName: String {
        guard let providerId = selectedChoice.providerId else {
            if let provider = effectiveProvider, let modelId = effectiveModelId {
                return "Default (\(model.modelLabel(providerId: provider.id, modelId: modelId)))"
            }
            return "Default"
        }
        if let modelId = selectedChoice.modelId {
            return model.modelLabel(providerId: providerId, modelId: modelId)
        }
        return model.providers.first(where: { $0.id == providerId })?.name ?? "Default"
    }

    private func effortDisplayName(_ level: String) -> String {
        if level == "xhigh" { return "Extra high" }
        return level.prefix(1).uppercased() + level.dropFirst()
    }

    private func selectionKey(providerId: String, modelId: String?) -> String {
        "\(providerId)\n\(modelId ?? "")"
    }

    private func catalogModels(for provider: ProviderSummary) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        let catalog = model.providerModels[provider.id]?.models ?? []
        for id in catalog where !id.isEmpty && seen.insert(id).inserted {
            result.append(id)
        }
        if let fallback = provider.modelId, !fallback.isEmpty, seen.insert(fallback).inserted {
            result.append(fallback)
        }
        return result
    }

    private var canStart: Bool {
        !starting
            && !selectedProjectId.isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if model.projects.isEmpty {
                    Section {
                        Text("Add a project in the web app before starting a thread.")
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                } else {
                    Section("Workspace") {
                        Picker("Project", selection: $selectedProjectId) {
                            ForEach(model.projects) { project in
                                Text(project.name).tag(project.id)
                            }
                        }

                        if !model.providers.isEmpty {
                            Button {
                                showModelPicker = true
                            } label: {
                                HStack(spacing: 8) {
                                    Text("Model")
                                        .foregroundStyle(Theme.foreground)
                                    Spacer(minLength: 8)
                                    if let provider = effectiveProvider {
                                        ProviderLogoImage(
                                            kind: provider.kind,
                                            baseUrl: provider.baseUrl,
                                            size: 16
                                        )
                                    }
                                    Text(selectedModelDisplayName)
                                        .foregroundStyle(Theme.mutedForeground)
                                        .lineLimit(1)
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                            }

                            if !effortOptions.isEmpty {
                                Picker("Reasoning", selection: $selectedEffort) {
                                    Text("Default (\(effortDisplayName(effortFallback ?? effortOptions[0])))")
                                        .tag("")
                                    ForEach(effortOptions, id: \.self) { level in
                                        Text(effortDisplayName(level)).tag(level)
                                    }
                                }
                            }
                        }
                    }
                    .listRowBackground(Theme.card)

                    Section("Prompt") {
                        TextField(
                            "What should we build?",
                            text: $prompt,
                            axis: .vertical
                        )
                        .lineLimit(4...10)
                        .accessibilityIdentifier("newThreadPrompt")
                    }
                    .listRowBackground(Theme.card)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.destructive)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedScreen()
            .navigationTitle("New thread")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if starting {
                        ProgressView()
                    } else {
                        Button("Start") { Task { await start() } }
                            .disabled(!canStart)
                            .accessibilityIdentifier("startThreadButton")
                    }
                }
            }
            .onAppear {
                if selectedProjectId.isEmpty {
                    selectedProjectId = initialProjectId ?? model.projects.first?.id ?? ""
                }
            }
            .task {
                for provider in model.providers where model.providerModels[provider.id] == nil {
                    _ = try? await model.refetchProviderModels(provider)
                }
            }
            .sheet(isPresented: $showModelPicker) {
                NewThreadModelPickerSheet(
                    selectedProviderId: selectedChoice.providerId,
                    selectedModelId: selectedChoice.modelId,
                    catalogModels: catalogModels(for:),
                    onSelectDefault: {
                        selectedModelKey = ""
                        selectedEffort = ""
                        showModelPicker = false
                    },
                    onSelectModel: { providerId, modelId in
                        selectedModelKey = selectionKey(providerId: providerId, modelId: modelId)
                        selectedEffort = ""
                        showModelPicker = false
                    }
                )
            }
        }
    }

    private func start() async {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !selectedProjectId.isEmpty else { return }

        starting = true
        errorMessage = nil
        do {
            let project = model.projects.first { $0.id == selectedProjectId }
            let choice = selectedChoice
            let effort = effortOptions.isEmpty ? nil : activeEffort
            let created = try await model.startThread(
                projectId: selectedProjectId,
                runtimeId: project?.runtimeId,
                prompt: trimmed,
                providerId: choice.providerId,
                modelId: choice.modelId,
                reasoningEffort: effort
            )
            dismiss()
            onCreated(created)
        } catch {
            errorMessage = error.localizedDescription
        }
        starting = false
    }
}

private struct NewThreadModelPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let selectedProviderId: String?
    let selectedModelId: String?
    let catalogModels: (ProviderSummary) -> [String]
    let onSelectDefault: () -> Void
    let onSelectModel: (String, String?) -> Void

    @State private var query = ""
    @State private var loadingModels = false

    private var groupedProviders: [(provider: ProviderSummary, choices: [(id: String, label: String)])] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.providers.compactMap { provider in
            let ids = catalogModels(provider)
            let choices = ids.compactMap { id -> (id: String, label: String)? in
                let label = model.modelLabel(providerId: provider.id, modelId: id)
                if !needle.isEmpty {
                    let haystack = "\(label) \(id) \(provider.name)".lowercased()
                    guard haystack.contains(needle) else { return nil }
                }
                return (id: id, label: label)
            }
            if choices.isEmpty && !ids.isEmpty {
                return nil
            }
            if ids.isEmpty && !needle.isEmpty && !provider.name.lowercased().contains(needle) {
                return nil
            }
            return (provider: provider, choices: choices)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button(action: onSelectDefault) {
                    HStack {
                        Text("Use default model")
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        if selectedProviderId == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.foreground)
                        }
                    }
                }
                .listRowBackground(Theme.card)

                if groupedProviders.isEmpty {
                    Text(loadingModels ? "Loading models…" : "No models found")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                } else {
                    ForEach(groupedProviders, id: \.provider.id) { group in
                        Section {
                            if group.choices.isEmpty {
                                Button {
                                    onSelectModel(group.provider.id, nil)
                                } label: {
                                    HStack {
                                        Text(group.provider.name)
                                            .foregroundStyle(Theme.foreground)
                                        Spacer()
                                        if selectedProviderId == group.provider.id && selectedModelId == nil {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Theme.foreground)
                                        }
                                    }
                                }
                                .listRowBackground(Theme.card)
                            } else {
                                ForEach(group.choices, id: \.id) { choice in
                                    Button {
                                        onSelectModel(group.provider.id, choice.id)
                                    } label: {
                                        HStack(spacing: 8) {
                                            ProviderLogoImage(
                                                kind: group.provider.kind,
                                                baseUrl: group.provider.baseUrl,
                                                size: 16
                                            )
                                            Text(choice.label)
                                                .foregroundStyle(Theme.foreground)
                                                .lineLimit(1)
                                            Spacer()
                                            if selectedProviderId == group.provider.id
                                                && selectedModelId == choice.id
                                            {
                                                Image(systemName: "checkmark")
                                                    .foregroundStyle(Theme.foreground)
                                            }
                                        }
                                    }
                                    .listRowBackground(Theme.card)
                                }
                            }
                        } header: {
                            HStack(spacing: 6) {
                                ProviderLogoImage(
                                    kind: group.provider.kind,
                                    baseUrl: group.provider.baseUrl,
                                    size: 14
                                )
                                Text(group.provider.name)
                                if ProviderCatalog.isSubscription(group.provider.kind) {
                                    Text("Subscription")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                            }
                        }
                    }
                }
            }
            .themedScreen()
            .searchable(text: $query, prompt: loadingModels ? "Loading models…" : "Search models…")
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                let missing = model.providers.filter { model.providerModels[$0.id] == nil }
                guard !missing.isEmpty else { return }
                loadingModels = true
                for provider in missing {
                    _ = try? await model.refetchProviderModels(provider)
                }
                loadingModels = false
            }
        }
    }
}
