import AvenKit
import SwiftUI

struct BotSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let bot: Bot
    var onDeleted: () -> Void

    @State private var name: String
    @State private var description: String
    @State private var instruction: String
    @State private var selectedColor: String
    @State private var selectedFamily: String
    @State private var selectedAccessory: String
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDelete = false

    init(bot: Bot, onDeleted: @escaping () -> Void = {}) {
        self.bot = bot
        self.onDeleted = onDeleted
        let look = BotAvatarStyle.look(for: bot.id, avatar: bot.avatar)
        _name = State(initialValue: bot.name)
        _description = State(initialValue: bot.description)
        _instruction = State(initialValue: bot.instruction)
        _selectedColor = State(initialValue: look.color)
        _selectedFamily = State(initialValue: look.family)
        _selectedAccessory = State(initialValue: look.accessory)
    }

    private var previewAvatarJSON: String {
        var setting = BotAvatarStyle.parseSetting(bot.avatar) ?? BotAvatarSetting()
        setting.color = selectedColor
        setting.family = selectedFamily
        setting.accessory = selectedAccessory
        guard let data = try? JSONEncoder().encode(setting),
            let str = String(data: data, encoding: .utf8)
        else {
            return bot.avatar
        }
        return str
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 14) {
                        BotAvatarView(
                            botId: bot.id,
                            avatar: previewAvatarJSON,
                            mood: model.workingBotIds.contains(bot.id) ? .working : .idle,
                            size: 84
                        )

                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6),
                            spacing: 10
                        ) {
                            ForEach(BotAvatarStyle.paletteHex, id: \.self) { hex in
                                Button {
                                    selectedColor = hex
                                } label: {
                                    Circle()
                                        .fill(BotAvatarStyle.color(hex: hex))
                                        .frame(width: 28, height: 28)
                                        .overlay(
                                            Circle()
                                                .stroke(
                                                    selectedColor.lowercased() == hex.lowercased()
                                                        ? Theme.foreground
                                                        : Color.clear,
                                                    lineWidth: 2.5
                                                )
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.top, 4)

                        Picker("Shape", selection: $selectedFamily) {
                            ForEach(BotAvatarSDF.families, id: \.self) { family in
                                Text(family.capitalized).tag(family)
                            }
                        }
                        .tint(Theme.foreground)

                        Picker("Accessory", selection: $selectedAccessory) {
                            ForEach(BotAvatarSDF.accessories, id: \.self) { accessory in
                                Text(accessory.capitalized).tag(accessory)
                            }
                        }
                        .tint(Theme.foreground)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                } header: {
                    Text("Avatar")
                } footer: {
                    Text("Who the bot is. It follows the instruction in every chat; what it sends and how fast it types are its own.")
                }
                .listRowBackground(Theme.card)

                Section("Identity") {
                    TextField("Name", text: $name)
                        .foregroundStyle(Theme.foreground)
                    TextField("What it is for, in a line", text: $description)
                        .foregroundStyle(Theme.foreground)
                }
                .listRowBackground(Theme.card)

                Section("Instruction") {
                    TextEditor(text: $instruction)
                        .frame(minHeight: 120)
                        .foregroundStyle(Theme.foreground)
                        .scrollContentBackground(.hidden)
                }
                .listRowBackground(Theme.card)

                if let error {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Theme.destructive)
                    }
                    .listRowBackground(Theme.card)
                }

                if !bot.isMain {
                    Section {
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            HStack {
                                Image("myna-archive")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 16, height: 16)
                                Text("Delete bot")
                            }
                            .foregroundStyle(Theme.destructive)
                        }
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedScreen()
            .navigationTitle("Bot settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        Task { await save() }
                    }
                    .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Delete \(bot.name)?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete bot", role: .destructive) {
                    Task { await remove() }
                }
            } message: {
                Text("Its chat, schedules, goal and notes are deleted with it. This cannot be undone.")
            }
        }
    }

    private func save() async {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        saving = true
        error = nil
        defer { saving = false }

        do {
            _ = try await model.updateBot(
                id: bot.id,
                patch: BotPatch(
                    name: trimmedName,
                    description: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    instruction: instruction,
                    avatar: previewAvatarJSON
                )
            )
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove() async {
        saving = true
        defer { saving = false }
        do {
            try await model.deleteBot(id: bot.id)
            dismiss()
            onDeleted()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
