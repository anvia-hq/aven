import AvenKit
import SwiftUI
import UniformTypeIdentifiers

struct SkillsSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var installSource = ""
    @State private var installChoices: [SkillChoice] = []
    @State private var installedFolders: Set<String> = []
    @State private var busyAction: BusyAction?
    @State private var showingFolderImporter = false
    @State private var showingZipImporter = false
    @State private var skillToDelete: Skill?
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @FocusState private var isInstallFocused: Bool

    private enum BusyAction {
        case install
        case uploadFolder
        case uploadZip
    }

    private var isBusy: Bool {
        busyAction != nil
    }

    private var replacedSkillNames: Set<String> {
        Set(model.skills.filter(\.enabled).map(\.name))
    }

    var body: some View {
        List {
            Section {
            } header: {
                Text(
                    "Instructions for particular kinds of task. The agent sees each skill's name and description, and reads the rest in its sandbox, in /skills, when a task calls for it."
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

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                }
            }

            if !model.skillsLoaded {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading skills…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            } else {
                Section {
                    installRow
                        .listRowBackground(Theme.card)

                    if !installChoices.isEmpty {
                        installChoicesRow
                            .listRowBackground(Theme.card)
                    }

                    Button {
                        showingFolderImporter = true
                    } label: {
                        uploadActionRow(
                            title: "Upload folder",
                            systemImage: "folder",
                            isLoading: busyAction == .uploadFolder
                        )
                    }
                    .disabled(isBusy)
                    .listRowBackground(Theme.card)

                    Button {
                        showingZipImporter = true
                    } label: {
                        uploadActionRow(
                            title: "Upload .zip",
                            systemImage: "doc.zipper",
                            isLoading: busyAction == .uploadZip
                        )
                    }
                    .disabled(isBusy)
                    .listRowBackground(Theme.card)
                } header: {
                    Text("Yours")
                } footer: {
                    Text(
                        "Needs a folder with SKILL.md (optional references/ and scripts/), a .zip, or a GitHub / skills.sh link. Same-name skills replace yours."
                    )
                }

                if !model.skills.isEmpty {
                    Section {
                        ForEach(model.skills) { skill in
                            PersonalSkillRow(
                                skill: skill,
                                onToggle: { enabled in
                                    Task { await setEnabled(skill, enabled: enabled) }
                                },
                                onDelete: {
                                    skillToDelete = skill
                                }
                            )
                            .listRowBackground(Theme.card)
                        }
                    } footer: {
                        Text("Every thread you send a message in has these, in any workspace.")
                    }
                }

                Section {
                    ForEach(model.builtinSkills, id: \.name) { skill in
                        BuiltinSkillRow(
                            skill: skill,
                            isReplaced: replacedSkillNames.contains(skill.name)
                        )
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text("Built-in")
                } footer: {
                    Text("Every thread has these. One of yours with the same name takes its place.")
                }

                Section {
                    repositoryInstruction
                        .listRowBackground(Theme.card)
                } header: {
                    Text("Repository")
                } footer: {
                    Text("A project's own skills, for every thread of it.")
                }
            }
        }
        .themedScreen()
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Skills")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if !model.skillsLoaded {
                await refresh()
            }
        }
        .refreshable {
            await refresh()
        }
        .background {
            Color.clear
                .fileImporter(
                    isPresented: $showingFolderImporter,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    Task { await handleImportedFile(result, mode: .folder) }
                }
        }
        .background {
            Color.clear
                .fileImporter(
                    isPresented: $showingZipImporter,
                    allowedContentTypes: [.zip],
                    allowsMultipleSelection: false
                ) { result in
                    Task { await handleImportedFile(result, mode: .zip) }
                }
        }
        .confirmationDialog(
            "Remove skill?",
            isPresented: Binding(
                get: { skillToDelete != nil },
                set: { if !$0 { skillToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = skillToDelete {
                Button("Remove", role: .destructive) {
                    Task { await removeSkill(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                skillToDelete = nil
            }
        } message: {
            if let target = skillToDelete {
                Text("\"\(target.name)\" will be removed.")
            }
        }
    }

    private var installRow: some View {
        let canInstall = !isBusy && !installSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isActive = canInstall || busyAction == .install
        return HStack(spacing: 10) {
            Image(systemName: "link")
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
                .frame(minWidth: 20)
                .accessibilityHidden(true)

            TextField("owner/repo@skill-name", text: $installSource)
                .focused($isInstallFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .accessibilityLabel("A skill to install")
                .onChange(of: installSource) { _, _ in
                    installChoices = []
                    installedFolders = []
                }
                .onSubmit {
                    Task { await installFromSource() }
                }

            Button {
                Task { await installFromSource() }
            } label: {
                ZStack {
                    Text("Install")
                        .font(.caption.weight(.semibold))
                        .opacity(busyAction == .install ? 0 : 1)

                    if busyAction == .install {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.primaryForeground)
                            .accessibilityLabel("Installing")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(isActive ? Theme.primaryForeground : Theme.mutedForeground)
                .background(
                    isActive ? Theme.primary : Theme.secondary,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isActive ? Color.clear : Theme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.borderless)
            .disabled(!canInstall)
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 30 }
    }

    private var installChoicesRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(
                "That repository has \(installChoices.count) skills. Install the ones you want:"
            )
            .font(.caption)
            .foregroundStyle(Theme.mutedForeground)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(installChoices) { choice in
                    let alreadyInstalled = installedFolders.contains(choice.folder)
                    Button {
                        Task { await installChoice(choice) }
                    } label: {
                        HStack(spacing: 4) {
                            if alreadyInstalled {
                                Image(systemName: "checkmark")
                            }
                            Text(choice.name)
                                .lineLimit(1)
                        }
                        .font(.caption.weight(.medium))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isBusy || alreadyInstalled)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func uploadActionRow(title: String, systemImage: String, isLoading: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.subheadline)
                .foregroundStyle(Theme.mutedForeground)
                .frame(minWidth: 20)
                .accessibilityHidden(true)

            Text(title)
                .foregroundStyle(Theme.foreground)

            Spacer()

            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Uploading")
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityHidden(true)
            }
        }
        .opacity(isBusy && !isLoading ? 0.5 : 1)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 30 }
    }

    private var repositoryInstruction: some View {
        (Text("Put them in ")
            + Text(".aven/skills/<name>/SKILL.md").font(.system(.footnote, design: .monospaced))
            + Text(
                " in the repository. They take the place of a skill of yours or a built-in one with the same name."
            ))
            .font(.footnote)
            .foregroundStyle(Theme.mutedForeground)
            .padding(.vertical, 2)
    }

    private func refresh() async {
        do {
            try await model.loadSkills()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func installFromSource() async {
        let trimmed = installSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !trimmed.isEmpty else { return }

        isInstallFocused = false
        busyAction = .install
        installedFolders = []
        errorMessage = nil
        statusMessage = nil
        defer { busyAction = nil }

        do {
            let result = try await model.installSkill(source: trimmed)
            switch result {
            case .choose(let choices):
                installChoices = choices
            case .installed(let skill):
                installChoices = []
                statusMessage = "Skill installed: \(skill.name)"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func installChoice(_ choice: SkillChoice) async {
        let trimmed = installSource.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusy, !trimmed.isEmpty else { return }

        busyAction = .install
        errorMessage = nil
        statusMessage = nil
        defer { busyAction = nil }

        do {
            let result = try await model.installSkill(source: trimmed, folder: choice.folder)
            if case .installed(let skill) = result {
                installedFolders.insert(choice.folder)
                statusMessage = "Skill installed: \(skill.name)"
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private enum ImportMode {
        case folder
        case zip
    }

    private func handleImportedFile(_ result: Result<[URL], Error>, mode: ImportMode) async {
        guard !isBusy else { return }

        switch result {
        case .failure(let error):
            errorMessage = error.localizedDescription
        case .success(let urls):
            guard let url = urls.first else { return }
            busyAction = mode == .folder ? .uploadFolder : .uploadZip
            errorMessage = nil
            statusMessage = nil
            defer { busyAction = nil }

            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let files: [SkillUploadFile]
                switch mode {
                case .folder:
                    files = try SkillArchiveReader.readDirectory(at: url)
                case .zip:
                    let data = try Data(contentsOf: url)
                    files = try SkillArchiveReader.readZip(data: data)
                }
                let saved = try await model.uploadSkill(files: files)
                statusMessage = "Skill uploaded: \(saved.name)"
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func setEnabled(_ skill: Skill, enabled: Bool) async {
        do {
            try await model.setSkillEnabled(skill, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeSkill(_ skill: Skill) async {
        skillToDelete = nil
        do {
            try await model.deleteSkill(skill)
            errorMessage = nil
            statusMessage = "Skill removed: \(skill.name)"
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct PersonalSkillRow: View {
    let skill: Skill
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(skill.name)
                    .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    .foregroundStyle(Theme.foreground)

                if !skill.description.isEmpty {
                    Text(skill.description)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(2)
                }

                Text(
                    "\(skill.fileCount == 1 ? "1 file" : "\(skill.fileCount) files") · \(SkillFormatting.fileSize(skill.size))"
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.mutedForeground)
            }

            Spacer(minLength: 8)

            Toggle(
                "Use \(skill.name)",
                isOn: Binding(
                    get: { skill.enabled },
                    set: { onToggle($0) }
                )
            )
            .labelsHidden()

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(6)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(skill.name)")
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("Remove", systemImage: "trash")
            }
        }
    }
}

private struct BuiltinSkillRow: View {
    let skill: BuiltinSkill
    let isReplaced: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(skill.name)
                    .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    .foregroundStyle(Theme.foreground)

                if !skill.description.isEmpty {
                    Text(skill.description)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            if isReplaced {
                Text("Replaced by yours")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.secondary, in: Capsule())
            }
        }
        .padding(.vertical, 4)
    }
}
