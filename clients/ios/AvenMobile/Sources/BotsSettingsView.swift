import AvenKit
import SwiftUI

struct BotsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var actionError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(
                    "The model each of your bots talks with. A bot with no model of its own uses your default provider."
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
                    .background(
                        Theme.destructive.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 10)
                    )
                }

                if model.bots.isEmpty {
                    Text("You have no bots yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Theme.border, lineWidth: 1)
                        )
                } else {
                    ForEach(model.bots) { bot in
                        BotSettingsSection(
                            bot: bot,
                            onClearError: { actionError = nil },
                            onError: { actionError = $0 }
                        )
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbarBackground(Theme.background, for: .navigationBar)
        .refreshable { await model.refresh() }
        .navigationTitle("Bots")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct BotSettingsSection: View {
    @Environment(AppModel.self) private var model

    let bot: Bot
    let onClearError: () -> Void
    let onError: (String) -> Void

    @State private var showModelPicker = false
    @State private var pickedEffort: String?
    @State private var compactionText: String
    @State private var isSavingCompaction = false
    @FocusState private var compactionFocused: Bool

    init(
        bot: Bot,
        onClearError: @escaping () -> Void,
        onError: @escaping (String) -> Void
    ) {
        self.bot = bot
        self.onClearError = onClearError
        self.onError = onError
        _compactionText = State(initialValue: bot.compactAfterTokens.map(String.init) ?? "")
    }

    private var provider: ProviderSummary? {
        guard let providerId = bot.providerId else { return nil }
        return model.providers.first { $0.id == providerId }
    }

    private var effectiveModelId: String? {
        guard let provider else { return nil }
        return bot.modelId ?? provider.modelId
    }

    private var effortLevels: [String] {
        guard let provider, let effectiveModelId else { return [] }
        return model.providerModels[provider.id]?.efforts?[effectiveModelId]?.options ?? []
    }

    private var effortFallback: String? {
        guard let provider, let effectiveModelId else { return nil }
        let control = model.providerModels[provider.id]?.efforts?[effectiveModelId]
        return control?.defaultValue
            ?? (effortLevels.contains("medium") ? "medium" : effortLevels.first)
    }

    private var currentEffort: String? {
        if let pickedEffort { return pickedEffort }
        if let saved = bot.reasoningEffort, effortLevels.contains(saved) {
            return saved
        }
        return effortFallback
    }

    private var modelButtonLabel: String {
        guard let provider else { return "Default model" }
        guard let effectiveModelId else { return "Provider default" }
        return model.modelLabel(providerId: provider.id, modelId: effectiveModelId)
    }

    private var computerLabel: String {
        if !bot.hasComputer { return "No computer" }
        guard let runtimeId = bot.runtimeId else { return "Default" }
        return model.runtimes.first { $0.id == runtimeId }?.name ?? "Default"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                BotAvatarView(
                    botId: bot.id,
                    avatar: bot.avatar,
                    mood: model.workingBotIds.contains(bot.id) ? .working : .idle,
                    size: 48
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(bot.name)
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)
                    if bot.isMain {
                        Text("Your main bot")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(spacing: 0) {
                modelRow
                effortSection
                Divider().background(Theme.border)
                compactionRow
                Divider().background(Theme.border)
                computerRow
            }
            .background(Theme.card.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Theme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .sheet(isPresented: $showModelPicker) {
            BotModelPickerSheet(
                bot: bot,
                selectedProviderId: bot.providerId,
                selectedModelId: effectiveModelId,
                onSelect: { patch in
                    showModelPicker = false
                    Task { await applyPatch(patch) }
                }
            )
        }
        .onChange(of: bot.compactAfterTokens) { _, newValue in
            if !compactionFocused {
                compactionText = newValue.map(String.init) ?? ""
            }
        }
        .onChange(of: compactionFocused) { _, focused in
            if !focused {
                Task { await commitCompaction() }
            }
        }
    }

    private var modelRow: some View {
        settingsRow(
            title: "Model",
            description: "Any model of your providers, or your default."
        ) {
            if model.providersLoaded && model.providers.isEmpty {
                NavigationLink {
                    ProvidersSettingsView()
                } label: {
                    Text("Add a provider to choose a model")
                        .font(.caption)
                        .underline()
                        .foregroundStyle(Theme.mutedForeground)
                }
            } else {
                Button {
                    showModelPicker = true
                } label: {
                    HStack(spacing: 7) {
                        if let provider {
                            ProviderLogoImage(
                                kind: provider.kind,
                                baseUrl: provider.baseUrl,
                                size: 15
                            )
                        }
                        Text(modelButtonLabel)
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.input, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var effortSection: some View {
        if provider == nil {
            Divider().background(Theme.border)
            settingsRow(
                title: "Reasoning effort",
                description: "Choose a model above to set how hard it thinks."
            ) {
                EmptyView()
            }
        } else if effortLevels.count >= 2, let active = currentEffort {
            Divider().background(Theme.border)
            settingsRow(
                title: "Reasoning effort",
                description:
                    "How hard the model thinks before it answers: more is slower and costs more."
            ) {
                HStack(spacing: 4) {
                    ForEach(effortLevels, id: \.self) { level in
                        let selected = active == level
                        Button {
                            pickedEffort = level
                            Task {
                                await applyPatch(BotPatch(reasoningEffort: .value(level)))
                                pickedEffort = nil
                            }
                        } label: {
                            Text(level.capitalized)
                                .font(.caption.weight(selected ? .semibold : .medium))
                                .foregroundStyle(
                                    selected ? Theme.primaryForeground : Theme.mutedForeground
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? Theme.primary : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Theme.muted, in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Theme.border, lineWidth: 1)
                )
            }
        }
    }

    @ViewBuilder
    private var compactionRow: some View {
        if let provider, ProviderCatalog.isSubscription(provider.kind) {
            settingsRow(
                title: "Summarize the chat after",
                description:
                    "\(provider.name) keeps the bot's conversation in its own session, so Aven summarizes nothing here; you still see every message."
            ) {
                EmptyView()
            }
        } else {
            settingsRow(
                title: "Summarize the chat after",
                description:
                    "Past this many tokens the bot's earlier turns are folded into a summary, so the chat can go on; you still see every message. Empty: when the chat fills 70% of the model's context window."
            ) {
                HStack(spacing: 8) {
                    TextField("Automatic", text: $compactionText)
                        .keyboardType(.numberPad)
                        .focused($compactionFocused)
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 9)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Theme.input, lineWidth: 1)
                        )
                        .onSubmit {
                            compactionFocused = false
                        }

                    if compactionDirty {
                        Button("Save") {
                            if compactionFocused {
                                compactionFocused = false
                            } else {
                                Task { await commitCompaction() }
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.primaryForeground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Theme.primary, in: RoundedRectangle(cornerRadius: 8))
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var compactionDirty: Bool {
        let written = compactionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let saved = bot.compactAfterTokens.map(String.init) ?? ""
        return written != saved
    }

    private var computerRow: some View {
        settingsRow(
            title: "Computer",
            description:
                "Where this bot's commands and files live, in a folder of its own under the runner's home (bots/<id>). Default is your registered computer (the one online, else the one seen last), or the server's built-in runner when you have none. No computer: everything that needs no machine still works, and the bot answers on the server."
        ) {
            Menu {
                Button {
                    Task { await applyPatch(BotPatch(hasComputer: false)) }
                } label: {
                    menuRowLabel("No computer", selected: !bot.hasComputer)
                }

                Button {
                    Task { await applyPatch(BotPatch(hasComputer: true, runtimeId: .null)) }
                } label: {
                    menuRowLabel("Default", selected: bot.hasComputer && bot.runtimeId == nil)
                }

                if !model.runtimes.isEmpty {
                    Divider()
                    ForEach(model.runtimes) { runtime in
                        Button {
                            Task {
                                await applyPatch(
                                    BotPatch(hasComputer: true, runtimeId: .value(runtime.id))
                                )
                            }
                        } label: {
                            let label = runtime.online
                                ? runtime.name
                                : "\(runtime.name) (offline)"
                            menuRowLabel(
                                label,
                                selected: bot.hasComputer && bot.runtimeId == runtime.id
                            )
                        }
                    }
                }
            } label: {
                HStack {
                    Text(computerLabel)
                        .font(.subheadline)
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.mutedForeground)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Theme.input, lineWidth: 1)
                )
            }
        }
    }

    private func menuRowLabel(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title)
            if selected {
                Image(systemName: "checkmark")
            }
        }
    }

    private func settingsRow<Control: View>(
        title: String,
        description: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                Text(description)
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
            control()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    private func applyPatch(_ patch: BotPatch) async {
        onClearError()
        do {
            try await model.updateBot(bot, patch: patch)
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func commitCompaction() async {
        guard !isSavingCompaction else { return }
        let written = compactionText.trimmingCharacters(in: .whitespacesAndNewlines)
        let next: Int?
        if written.isEmpty {
            next = nil
        } else if let parsed = Int(written), parsed >= 1_000, parsed <= 2_000_000 {
            next = parsed
        } else {
            onError(
                "Use a whole number of tokens from 1,000 to 2,000,000, or leave it empty."
            )
            compactionText = bot.compactAfterTokens.map(String.init) ?? ""
            return
        }

        guard next != bot.compactAfterTokens else { return }
        onClearError()
        isSavingCompaction = true
        defer { isSavingCompaction = false }
        let patchValue: PatchValue<Int> = next.map { .value($0) } ?? .null
        do {
            try await model.updateBot(bot, patch: BotPatch(compactAfterTokens: patchValue))
        } catch {
            compactionText = bot.compactAfterTokens.map(String.init) ?? ""
            onError(error.localizedDescription)
        }
    }
}

private struct BotModelPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model

    let bot: Bot
    let selectedProviderId: String?
    let selectedModelId: String?
    let onSelect: (BotPatch) -> Void

    @State private var query = ""
    @State private var loadingModels = false

    private var needle: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var groupedProviders: [(provider: ProviderSummary, choices: [(id: String, label: String)])] {
        model.providers.compactMap { provider in
            let catalog = model.providerModels[provider.id]
            var seen = Set<String>()
            var rawModels: [String] = []
            if let defaultModel = provider.modelId, !defaultModel.isEmpty, seen.insert(defaultModel).inserted {
                rawModels.append(defaultModel)
            }
            for id in catalog?.models ?? [] where seen.insert(id).inserted {
                rawModels.append(id)
            }
            let choices: [(id: String, label: String)] = rawModels.compactMap { modelId in
                let label = catalog?.labels?[modelId] ?? modelId
                if !needle.isEmpty {
                    let haystack = "\(label) \(modelId) \(provider.name) \(provider.id)".lowercased()
                    if !haystack.contains(needle) { return nil }
                }
                return (modelId, label)
            }
            if choices.isEmpty { return nil }
            return (provider, choices)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        onSelect(BotPatch(providerId: .null))
                    } label: {
                        HStack {
                            Text("Use my default model")
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            if selectedProviderId == nil {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Theme.foreground)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                if groupedProviders.isEmpty {
                    Text(loadingModels ? "Loading models…" : "No models found")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                } else {
                    ForEach(groupedProviders, id: \.provider.id) { group in
                        Section {
                            ForEach(group.choices, id: \.id) { choice in
                                Button {
                                    onSelect(
                                        BotPatch(
                                            providerId: .value(group.provider.id),
                                            modelId: .value(choice.id)
                                        )
                                    )
                                } label: {
                                    HStack {
                                        Text(choice.label)
                                            .foregroundStyle(Theme.foreground)
                                            .lineLimit(1)
                                        Spacer()
                                        if group.provider.id == selectedProviderId
                                            && choice.id == selectedModelId
                                        {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Theme.foreground)
                                        }
                                    }
                                }
                                .listRowBackground(Theme.card)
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
            .navigationTitle("Model of \(bot.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task {
                await ensureAllProviderModelsLoaded()
            }
        }
    }

    private func ensureAllProviderModelsLoaded() async {
        let missing = model.providers.filter { model.providerModels[$0.id] == nil }
        guard !missing.isEmpty else { return }
        loadingModels = true
        defer { loadingModels = false }
        await withTaskGroup(of: Void.self) { group in
            for provider in missing {
                group.addTask {
                    _ = try? await model.refetchProviderModels(provider)
                }
            }
        }
    }
}
