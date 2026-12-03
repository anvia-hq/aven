import AvenKit
import SwiftUI

struct MemorySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showingAddNote = false
    @State private var showingHistory = false
    @State private var editingNote: MemoryNote?
    @State private var noteToDelete: MemoryNote?
    @State private var errorMessage: String?

    private var shownSections: [MemoryFolderSection] {
        model.memorySections.filter { $0.key == "personal" || !$0.notes.isEmpty }
    }

    var body: some View {
        List {
            Section {
                Text(
                    "Notes your agents keep about you and your work, and read in later conversations. They are yours alone, in every workspace. Change or delete any of them."
                )
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .listRowBackground(Theme.background)
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Theme.destructive)
                        .listRowBackground(Theme.card)
                }
            }

            if !model.memoryLoaded {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading notes…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            } else {
                ForEach(shownSections) { section in
                    Section {
                        if section.notes.isEmpty {
                            Text(
                                "No notes yet. Your agents keep them as they learn about you, or tell one to remember something."
                            )
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                            .padding(.vertical, 6)
                            .listRowBackground(Theme.card)
                        } else {
                            ForEach(section.notes) { note in
                                MemoryNoteRow(
                                    note: note,
                                    onEdit: { editingNote = note },
                                    onDelete: { noteToDelete = note }
                                )
                                .listRowBackground(Theme.card)
                            }
                        }
                    } header: {
                        Text(section.label)
                    } footer: {
                        if !section.description.isEmpty {
                            Text(section.description)
                        }
                    }
                }
            }
        }
        .themedScreen()
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("History") {
                    showingHistory = true
                }
                Button {
                    showingAddNote = true
                } label: {
                    Label("Add note", systemImage: "plus")
                }
            }
        }
        .task {
            await reload()
        }
        .refreshable {
            await reload()
        }
        .sheet(isPresented: $showingAddNote) {
            MemoryNoteEditorSheet(
                note: nil,
                folders: model.memorySections
            )
        }
        .sheet(item: $editingNote) { note in
            MemoryNoteEditorSheet(
                note: note,
                folders: []
            )
        }
        .sheet(isPresented: $showingHistory) {
            MemoryHistorySheet(sections: model.memorySections)
        }
        .confirmationDialog(
            "Delete \(noteToDelete?.name ?? "note")?",
            isPresented: Binding(
                get: { noteToDelete != nil },
                set: { if !$0 { noteToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let note = noteToDelete {
                    Task { await delete(note) }
                }
            }
            Button("Cancel", role: .cancel) {
                noteToDelete = nil
            }
        }
    }

    private func reload() async {
        do {
            try await model.loadMemory()
            errorMessage = nil
        } catch {
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func delete(_ note: MemoryNote) async {
        noteToDelete = nil
        do {
            try await model.deleteMemoryNote(note)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct MemoryNoteRow: View {
    let note: MemoryNote
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(note.name)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)

                if !note.description.isEmpty {
                    Text(note.description)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }

                Text("Changed \(relativeMemoryTime(note.updatedAt))")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                Button(action: onEdit) {
                    Image("myna-pencil")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 16, height: 16)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit \(note.name)")

                Button(role: .destructive, action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(6)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(note.name)")
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }
}

private struct MemoryNoteEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let note: MemoryNote?
    let folders: [MemoryFolderSection]

    @State private var selectedFolderKey: String
    @State private var name: String
    @State private var noteBody: String
    @State private var busy = false
    @State private var errorMessage: String?

    init(note: MemoryNote?, folders: [MemoryFolderSection]) {
        self.note = note
        self.folders = folders
        _selectedFolderKey = State(initialValue: folders.first?.key ?? "personal")
        _name = State(initialValue: note?.name ?? "")
        _noteBody = State(initialValue: note?.body ?? MemoryCatalog.defaultNoteBody)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameError: String? {
        guard !trimmedName.isEmpty else { return nil }
        return MemoryCatalog.isValidNoteName(trimmedName) ? nil : MemoryCatalog.noteNameRule
    }

    private var canSave: Bool {
        !busy
            && MemoryCatalog.isValidNoteName(trimmedName)
            && !noteBody.isEmpty
            && noteBody.count <= MemoryCatalog.noteMaxLength
            && (note != nil || folders.contains { $0.key == selectedFolderKey })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        "One fact your agents should know in later conversations. Start it with a description line, as your agents do, so they can tell when it matters."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.background)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                }

                if note == nil, !folders.isEmpty {
                    Section("Folder") {
                        Picker("Folder", selection: $selectedFolderKey) {
                            ForEach(folders) { folder in
                                Text(folder.label).tag(folder.key)
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                }

                Section {
                    TextField("prefers-small-commits.md", text: $name)
                        .font(.body.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(Theme.card)
                } header: {
                    Text("Name")
                } footer: {
                    if let nameError {
                        Text(nameError)
                            .foregroundStyle(Theme.destructive)
                    }
                }

                Section {
                    TextEditor(text: $noteBody)
                        .font(.caption.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 180)
                        .listRowBackground(Theme.card)
                } header: {
                    Text("Note")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Type is user, feedback, project or reference. Never put a secret in a note.")
                        if noteBody.count > MemoryCatalog.noteMaxLength {
                            Text("Maximum \(MemoryCatalog.noteMaxLength) characters (\(noteBody.count)/\(MemoryCatalog.noteMaxLength)).")
                                .foregroundStyle(Theme.destructive)
                        }
                    }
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
            .navigationTitle(note.map { "Edit \($0.name)" } ?? "Add a note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(busy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(note == nil ? "Add note" : "Save changes") {
                        Task { await save() }
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private func save() async {
        busy = true
        errorMessage = nil
        defer { busy = false }

        do {
            if let note {
                try await model.updateMemoryNote(note, name: trimmedName, body: noteBody)
            } else if let folder = folders.first(where: { $0.key == selectedFolderKey })?.folder {
                try await model.createMemoryNote(folder: folder, name: trimmedName, body: noteBody)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct MemoryHistorySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let sections: [MemoryFolderSection]

    @State private var events: [MemoryEvent]?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Who saved, changed or deleted each note, latest first.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.background)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Theme.destructive)
                            .listRowBackground(Theme.card)
                    }
                }

                if let events {
                    if events.isEmpty {
                        Section {
                            Text("Nothing has been changed yet.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.mutedForeground)
                                .listRowBackground(Theme.card)
                        }
                    } else {
                        Section {
                            ForEach(events) { event in
                                VStack(alignment: .leading, spacing: 4) {
                                    eventTitle(event)
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.foreground)

                                    Text("\(MemoryCatalog.folderLabel(for: event, in: sections)) · \(relativeMemoryTime(event.at))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                                .padding(.vertical, 2)
                                .listRowBackground(Theme.card)
                            }
                        }
                    }
                } else if errorMessage == nil {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Loading history…")
                                .font(.subheadline)
                                .foregroundStyle(Theme.mutedForeground)
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
            .themedScreen()
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                do {
                    events = try await model.loadMemoryHistory()
                } catch {
                    if !Task.isCancelled {
                        errorMessage = error.localizedDescription
                        events = []
                    }
                }
            }
        }
    }

    private func eventTitle(_ event: MemoryEvent) -> Text {
        let who: String
        switch event.source {
        case .person: who = "You"
        case .thread: who = "A thread's agent"
        case .bot: who = "A bot"
        case .app: who = "Aven"
        }

        let verb: String
        switch event.action {
        case .created: verb = "saved"
        case .updated: verb = "changed"
        case .removed: verb = "deleted"
        case .renamed: verb = "renamed"
        }

        var text = Text(who).fontWeight(.medium) + Text(" \(verb) ")
        if let from = event.from, !from.isEmpty {
            text = text + Text(from).font(.subheadline.monospaced()) + Text(" to ")
        }
        return text + Text(event.name).font(.subheadline.monospaced())
    }
}

private func relativeMemoryTime(_ isoString: String) -> String {
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]

    guard let date = withFraction.date(from: isoString) ?? plain.date(from: isoString) else {
        return isoString
    }
    return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
}
