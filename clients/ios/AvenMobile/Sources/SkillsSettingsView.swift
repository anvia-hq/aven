import AvenKit
import SwiftUI
import UniformTypeIdentifiers

struct SkillsSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var installSource = ""
    @State private var installChoices: [SkillChoice] = []
    @State private var installedFolders: Set<String> = []
    @State private var isBusy = false
    @State private var showingFolderImporter = false
    @State private var showingZipImporter = false
    @State private var skillToDelete: Skill?
    @State private var errorMessage: String?
    @State private var statusMessage: String?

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
                    uploadAndInstallCard
                        .listRowBackground(Theme.card)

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
                } header: {
                    Text("Yours")
                } footer: {
                    Text("Every thread you send a message in has these, in any workspace.")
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

    private var uploadAndInstallCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                "A skill is a folder with a SKILL.md, and optionally references/ and scripts/. Upload the folder, or upload a .zip of it, or install one from a link to GitHub or skills.sh. A skill with the same name replaces one you have."
            )
            .font(.caption)
            .foregroundStyle(Theme.mutedForeground)

            HStack(spacing: 8) {
                Button {
                    showingFolderImporter = true
                } label: {
                    Label("Upload folder", systemImage: "folder")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .disabled(isBusy)
                .fileImporter(
                    isPresented: $showingFolderImporter,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    Task { await handleImportedFile(result, mode: .folder) }
                }

                Button {
                    showingZipImporter = true
                } label: {
                    Label("Upload .zip", systemImage: "doc.zipper")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .disabled(isBusy)
                .fileImporter(
                    isPresented: $showingZipImporter,
                    allowedContentTypes: [.zip],
                    allowsMultipleSelection: false
                ) { result in
                    Task { await handleImportedFile(result, mode: .zip) }
                }
            }

            Divider()

            HStack(spacing: 8) {
                TextField("owner/repo@skill-name", text: $installSource)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Theme.border, lineWidth: 1)
                    )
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
                    if isBusy {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 56)
                    } else {
                        Label("Install", systemImage: "arrow.down.circle")
                            .font(.subheadline.weight(.medium))
                    }
                }
                .buttonStyle(.bordered)
                .disabled(
                    isBusy || installSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if !installChoices.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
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
            }
        }
        .padding(.vertical, 4)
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

        isBusy = true
        installedFolders = []
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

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

        isBusy = true
        errorMessage = nil
        statusMessage = nil
        defer { isBusy = false }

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
            isBusy = true
            errorMessage = nil
            statusMessage = nil
            defer { isBusy = false }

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
