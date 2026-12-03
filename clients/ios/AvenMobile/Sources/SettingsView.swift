import AvenKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    var onOpenSidebar: () -> Void
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("Personal") {
                    NavigationLink {
                        AccountSettingsView()
                    } label: {
                        Label("General", image: "myna-cog")
                    }
                    .listRowBackground(Theme.card)

                    NavigationLink {
                        ProfileView()
                    } label: {
                        Label("Profile", image: "myna-user-circle")
                    }
                    .listRowBackground(Theme.card)

                    NavigationLink {
                        PersonalVariablesView()
                    } label: {
                        Label("Personal variables", image: "myna-lock")
                    }
                    .listRowBackground(Theme.card)
                }

                Section("Agents") {
                    NavigationLink {
                        ProvidersSettingsView()
                    } label: {
                        HStack {
                            Label("Providers", image: "myna-microchip")
                            Spacer()
                            if !model.providers.isEmpty {
                                Text("\(model.providers.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)

                    NavigationLink {
                        BotsSettingsView()
                    } label: {
                        HStack {
                            Label("Bots", image: "bot-line")
                            Spacer()
                            if !model.bots.isEmpty {
                                Text("\(model.bots.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                    NavigationLink {
                        MemorySettingsView()
                    } label: {
                        Label("Memory", image: "tabler-id")
                    }
                    .listRowBackground(Theme.card)
                    NavigationLink {
                        SkillsSettingsView()
                    } label: {
                        Label("Skills", image: "tabler-book")
                    }
                    .listRowBackground(Theme.card)
                    NavigationLink {
                        MCPSettingsView()
                    } label: {
                        Label("MCP", image: "mcp-line")
                    }
                    .listRowBackground(Theme.card)
                    NavigationLink {
                        WebhooksSettingsView()
                    } label: {
                        Label("Webhooks", image: "tabler-webhook")
                    }
                    .listRowBackground(Theme.card)
                }

                Section("Workspace") {
                    NavigationLink {
                        RuntimesSettingsView()
                    } label: {
                        HStack {
                            Label("Runtimes", image: "tabler-codeblock")
                            Spacer()
                            let onlineCount = model.runtimes.filter(\.online).count
                            if !model.runtimes.isEmpty {
                                Text("\(onlineCount)/\(model.runtimes.count)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    .listRowBackground(Theme.card)

                    settingsPlaceholderLink("Members", icon: "myna-users", summary: "Workspace members and invitations (Phase 3).")
                    settingsPlaceholderLink("GitHub", icon: "github-mark", summary: "GitHub integration status (Phase 3).")
                    settingsPlaceholderLink("Workspace variables", icon: "myna-key", summary: "Shared environment variables (Phase 4).")
                    settingsPlaceholderLink("Decision model", icon: "myna-flag", summary: "Workspace decision model (Phase 4).")
                }

                Section {
                    Button(role: .destructive) {
                        confirmSignOut = true
                    } label: {
                        Label("Sign out", image: "myna-logout")
                            .foregroundStyle(Theme.destructive)
                    }
                    .listRowBackground(Theme.card)
                }
            }
            .themedScreen()
            .navigationTitle("Settings")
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
            }
            .confirmationDialog("Sign out of Aven?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { model.signOut() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You'll need to scan a new QR code from the web app to sign back in.")
            }
        }
    }

    private func settingsPlaceholderLink(_ title: String, icon: String, summary: String) -> some View {
        NavigationLink {
            PlaceholderSettingsView(title: title, icon: icon, summary: summary)
        } label: {
            Label(title, image: icon)
        }
        .listRowBackground(Theme.card)
    }
}

struct AccountSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section("Account") {
                if let user = model.session?.user {
                    LabeledContent("Name", value: user.name)
                        .listRowBackground(Theme.card)
                    LabeledContent("Email", value: user.email)
                        .listRowBackground(Theme.card)
                }
                LabeledContent("Server", value: model.serverHost)
                    .listRowBackground(Theme.card)
            }
        }
        .themedScreen()
        .navigationTitle("General")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct RuntimesSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.runtimes.isEmpty {
                Text("No runtimes connected yet.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .listRowBackground(Theme.card)
            } else {
                ForEach(model.runtimes) { runtime in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(runtime.online ? Theme.success : Theme.mutedForeground.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(runtime.name)
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        Text(runtime.online ? "Online" : "Offline")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            }
        }
        .themedScreen()
        .refreshable { await model.refresh() }
        .navigationTitle("Runtimes")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PlaceholderSettingsView: View {
    let title: String
    let icon: String
    let summary: String

    var body: some View {
        ContentUnavailableView(title, image: icon, description: Text(summary))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}
