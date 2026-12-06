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

    private var effortOptions: [String] {
        guard let providerId = selectedChoice.providerId,
              let modelId = selectedChoice.modelId
        else { return [] }
        let options = model.providerModels[providerId]?.efforts?[modelId]?.options ?? []
        return options.count > 1 ? options : []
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
                            Picker("Model", selection: $selectedModelKey) {
                                Text("Default").tag("")
                                ForEach(model.providers) { provider in
                                    let catalog = catalogModels(for: provider)
                                    if catalog.isEmpty {
                                        Text(provider.name).tag(selectionKey(providerId: provider.id, modelId: nil))
                                    } else {
                                        Section(provider.name) {
                                            ForEach(catalog, id: \.self) { modelId in
                                                Text(model.modelLabel(providerId: provider.id, modelId: modelId))
                                                    .tag(selectionKey(providerId: provider.id, modelId: modelId))
                                            }
                                        }
                                    }
                                }
                            }
                            .onChange(of: selectedModelKey) {
                                selectedEffort = ""
                            }

                            if !effortOptions.isEmpty {
                                Picker("Reasoning", selection: $selectedEffort) {
                                    Text("Default").tag("")
                                    ForEach(effortOptions, id: \.self) { level in
                                        Text(level.capitalized).tag(level)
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
            let created = try await model.startThread(
                projectId: selectedProjectId,
                runtimeId: project?.runtimeId,
                prompt: trimmed,
                providerId: choice.providerId,
                modelId: choice.modelId,
                reasoningEffort: selectedEffort.isEmpty ? nil : selectedEffort
            )
            dismiss()
            onCreated(created)
        } catch {
            errorMessage = error.localizedDescription
        }
        starting = false
    }
}
