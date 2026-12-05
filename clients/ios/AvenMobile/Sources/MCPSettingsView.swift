import AvenKit
import SwiftUI

struct MCPSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var activeTab: McpTab = .servers
    @State private var showingAddServer = false
    @State private var editingServer: McpServer?
    @State private var serverToDelete: McpServer?
    @State private var showingNewToken = false
    @State private var tokenToDelete: AccessToken?
    @State private var errorMessage: String?
    @Namespace private var tabNamespace

    private enum McpTab: String, CaseIterable, Identifiable {
        case servers
        case access

        var id: String { rawValue }

        var title: String {
            switch self {
            case .servers: return "Servers"
            case .access: return "Access tokens"
            }
        }

        var description: String {
            switch self {
            case .servers:
                return "Remote tool servers your agents can use. They are yours, in every workspace, and only your own bots and threads use them. Your bots can also add and change them when you ask."
            case .access:
                return "Let other tools and agents use Aven as you, through MCP. Each token has the permissions you choose, and you can remove it at any time."
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            tabSelector

            List {
                Section {
                } header: {
                    Text(activeTab.description)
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

                switch activeTab {
                case .servers:
                    serversSections
                case .access:
                    accessTokensSections
                }
            }
            .themedScreen()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("MCP")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if activeTab == .servers {
                        showingAddServer = true
                    } else {
                        showingNewToken = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(activeTab == .servers ? "Add server" : "New token")
            }
        }
        .task(id: activeTab) {
            await loadActiveTabIfNeeded()
        }
        .refreshable {
            await refreshActiveTab()
        }
        .sheet(isPresented: $showingAddServer) {
            McpServerEditorSheet { input in
                try await model.createMcpServer(input)
                errorMessage = nil
            }
        }
        .sheet(item: $editingServer) { server in
            McpServerEditorSheet(server: server) { input in
                try await model.updateMcpServer(server, input: input)
                errorMessage = nil
            }
        }
        .sheet(isPresented: $showingNewToken) {
            AccessTokenEditorSheet(endpointURL: model.mcpEndpointURL) { input in
                let created = try await model.createMcpAccessToken(input)
                errorMessage = nil
                return created
            }
        }
        .confirmationDialog(
            "Remove MCP server?",
            isPresented: Binding(
                get: { serverToDelete != nil },
                set: { if !$0 { serverToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = serverToDelete {
                Button("Remove", role: .destructive) {
                    Task { await removeServer(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                serverToDelete = nil
            }
        } message: {
            if let target = serverToDelete {
                Text("\"\(target.name)\" will be removed.")
            }
        }
        .confirmationDialog(
            "Remove access token?",
            isPresented: Binding(
                get: { tokenToDelete != nil },
                set: { if !$0 { tokenToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = tokenToDelete {
                Button("Remove", role: .destructive) {
                    Task { await removeToken(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                tokenToDelete = nil
            }
        } message: {
            if let target = tokenToDelete {
                Text("\"\(target.name)\" will stop working immediately.")
            }
        }
    }

    private var tabSelector: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(McpTab.allCases) { tab in
                    let isSelected = activeTab == tab
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTab = tab
                        }
                    } label: {
                        VStack(spacing: 0) {
                            Text(tab.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Theme.foreground : Theme.mutedForeground)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)

                            ZStack {
                                Color.clear.frame(height: 2)
                                if isSelected {
                                    Rectangle()
                                        .fill(Theme.primary)
                                        .frame(height: 2)
                                        .matchedGeometryEffect(id: "mcpActiveTab", in: tabNamespace)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(.horizontal, 16)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
        .background(Theme.background)
    }

    @ViewBuilder
    private var serversSections: some View {
        if !model.mcpServersLoaded {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading MCP servers…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                }
                .listRowBackground(Theme.card)
            }
        } else if model.mcpServers.isEmpty {
            Section {
                Text("No MCP servers yet. Add one, or ask one of your bots to.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.vertical, 8)
                    .listRowBackground(Theme.card)
            }
        } else {
            Section {
                ForEach(model.mcpServers) { server in
                    McpServerRow(
                        server: server,
                        onToggle: { enabled in
                            Task { await setServerEnabled(server, enabled: enabled) }
                        },
                        onEdit: {
                            editingServer = server
                        },
                        onDelete: {
                            serverToDelete = server
                        }
                    )
                    .listRowBackground(Theme.card)
                }
            }
        }
    }

    @ViewBuilder
    private var accessTokensSections: some View {
        if !model.mcpAccessTokensLoaded {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Loading access tokens…")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                }
                .listRowBackground(Theme.card)
            }
        } else {
            Section {
                if model.mcpAccessTokens.isEmpty {
                    Text("No access tokens yet. Make one for each tool that should reach Aven.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.vertical, 8)
                        .listRowBackground(Theme.card)
                } else {
                    ForEach(model.mcpAccessTokens) { token in
                        AccessTokenRow(token: token) {
                            tokenToDelete = token
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }

            Section {
                ConnectSnippetsGroup(
                    endpointURL: model.mcpEndpointURL,
                    token: "avn_your_token"
                )
            } header: {
                Text("Connect a tool")
            } footer: {
                Text(
                    "Point an MCP client at the endpoint and send a token as a Bearer header. The server also offers a guide, aven://guide, that tells an agent how to use Aven."
                )
            }
        }
    }

    private func loadActiveTabIfNeeded() async {
        switch activeTab {
        case .servers:
            if !model.mcpServersLoaded {
                await refreshActiveTab()
            }
        case .access:
            if !model.mcpAccessTokensLoaded {
                await refreshActiveTab()
            }
        }
    }

    private func refreshActiveTab() async {
        do {
            switch activeTab {
            case .servers:
                try await model.loadMcpServers()
            case .access:
                try await model.loadMcpAccessTokens()
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setServerEnabled(_ server: McpServer, enabled: Bool) async {
        do {
            try await model.setMcpServerEnabled(server, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeServer(_ server: McpServer) async {
        serverToDelete = nil
        do {
            try await model.deleteMcpServer(server)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeToken(_ token: AccessToken) async {
        tokenToDelete = nil
        do {
            try await model.deleteMcpAccessToken(token)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct McpServerRow: View {
    let server: McpServer
    let onToggle: (Bool) -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(server.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)

                    Text(server.target.label)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.secondary, in: Capsule())
                }

                Text(server.url)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(metadataLine)
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)

                if let lastError = server.lastError, !lastError.isEmpty {
                    Text("Could not connect: \(lastError)")
                        .font(.caption)
                        .foregroundStyle(Theme.destructive)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onEdit)

            Spacer(minLength: 6)

            Toggle(
                "Use \(server.name)",
                isOn: Binding(
                    get: { server.enabled },
                    set: { onToggle($0) }
                )
            )
            .labelsHidden()

            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(6)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Edit \(server.name)")

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(6)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(server.name)")
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("Remove", systemImage: "trash")
            }
            Button(action: onEdit) {
                Label("Edit", systemImage: "pencil")
            }
        }
    }

    private var metadataLine: String {
        let headersPart = server.headerNames.isEmpty
            ? "No headers"
            : "Headers: \(server.headerNames.joined(separator: ", "))"
        if let lastUsedAt = server.lastUsedAt, let rel = relativeTimeAgo(lastUsedAt) {
            return "\(headersPart) · Connected \(rel)"
        }
        return headersPart
    }
}

private struct AccessTokenRow: View {
    let token: AccessToken
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(token.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)

                    ForEach(token.permissions) { permission in
                        Text(permission.label)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(
                                permission == .destructive ? Theme.destructive : Theme.mutedForeground
                            )
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                permission == .destructive
                                    ? Theme.destructive.opacity(0.14)
                                    : Theme.secondary,
                                in: Capsule()
                            )
                    }
                }

                HStack(spacing: 4) {
                    Text("avn_…\(token.hint)")
                        .font(.system(.caption, design: .monospaced))
                    Text("·")
                    Text(usedPart)
                        .font(.caption)
                }
                .foregroundStyle(Theme.mutedForeground)
            }

            Spacer(minLength: 8)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(6)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(token.name)")
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    private var usedPart: String {
        if let lastUsedAt = token.lastUsedAt, let rel = relativeTimeAgo(lastUsedAt) {
            return "Used \(rel)"
        }
        return "Never used"
    }
}

private struct ConnectSnippetsGroup: View {
    let endpointURL: String
    let token: String

    var body: some View {
        SnippetCardRow(title: "Endpoint", value: endpointURL)
            .listRowBackground(Theme.card)

        SnippetCardRow(
            title: "Claude Code",
            value: McpConnectSnippets.claudeCodeCommand(endpointURL: endpointURL, token: token)
        )
        .listRowBackground(Theme.card)

        SnippetCardRow(
            title: "Any MCP client (JSON)",
            value: McpConnectSnippets.jsonConfig(endpointURL: endpointURL, token: token)
        )
        .listRowBackground(Theme.card)
    }
}

private struct SnippetCardRow: View {
    let title: String
    let value: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foreground)

                Spacer()

                Button {
                    UIPasteboard.general.string = value
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(copied ? Theme.success : Theme.mutedForeground)
                }
                .buttonStyle(.borderless)
            }

            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(Theme.mutedForeground)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }
}

private struct McpHeaderDraft: Identifiable {
    let id = UUID()
    var name: String
    var value: String
    var saved: Bool
}

private struct McpServerEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let server: McpServer?
    let onSave: (McpServerInput) async throws -> Void

    @State private var name: String
    @State private var url: String
    @State private var target: McpTarget
    @State private var allowLocal: Bool
    @State private var headers: [McpHeaderDraft]
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(server: McpServer? = nil, onSave: @escaping (McpServerInput) async throws -> Void) {
        self.server = server
        self.onSave = onSave
        _name = State(initialValue: server?.name ?? "")
        _url = State(initialValue: server?.url ?? "")
        _target = State(initialValue: server?.target ?? .all)
        _allowLocal = State(initialValue: server?.allowLocal ?? false)
        _headers = State(
            initialValue: (server?.headerNames ?? []).map {
                McpHeaderDraft(name: $0, value: "", saved: true)
            }
        )
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedURL: String {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        !isSaving
            && !trimmedName.isEmpty
            && trimmedName.count <= McpLimits.maxServerName
            && !trimmedURL.isEmpty
            && headers.allSatisfy { row in
                row.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || row.saved
                    || !row.value.isEmpty
            }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                } header: {
                    Text(
                        "A remote server your agents call over HTTP. Its tools are named after it."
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

                Section("Server") {
                    TextField("Team notes", text: $name)
                        .listRowBackground(Theme.card)

                    TextField("https://mcp.example.com/mcp", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(Theme.card)

                    Picker("Used by", selection: $target) {
                        ForEach(McpTarget.allCases) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .listRowBackground(Theme.card)
                }

                Section {
                    ForEach($headers) { $row in
                        HStack(spacing: 8) {
                            TextField("Authorization", text: $row.name)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .disabled(row.saved)
                                .foregroundStyle(row.saved ? Theme.mutedForeground : Theme.foreground)

                            SecureField(
                                row.saved ? "Saved: leave blank to keep" : "Bearer …",
                                text: $row.value
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                            Button(role: .destructive) {
                                headers.removeAll { $0.id == row.id }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(row.name.isEmpty ? "header" : row.name)")
                        }
                        .listRowBackground(Theme.card)
                    }

                    if headers.count < McpLimits.maxHeaders {
                        Button {
                            headers.append(McpHeaderDraft(name: "", value: "", saved: false))
                        } label: {
                            Label("Add header", systemImage: "plus")
                                .font(.subheadline)
                        }
                        .listRowBackground(Theme.card)
                    }
                } header: {
                    Text("Headers")
                } footer: {
                    Text(
                        "Sent with every request, for a token such as Authorization. A value is kept secret: it is never shown again."
                    )
                }

                Section {
                    Toggle("On my own machine or network", isOn: $allowLocal)
                        .listRowBackground(Theme.card)
                } footer: {
                    Text(
                        "Servers at a local or private address are refused unless you say so. Only turn this on for a server you run yourself."
                    )
                }
            }
            .themedScreen()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(server.map { "Edit \($0.name)" } ?? "Add an MCP server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(server == nil ? "Add server" : "Save changes")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func submit() async {
        guard canSubmit else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let mappedHeaders: [McpHeaderInput] = headers.compactMap { row in
            let headerName = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !headerName.isEmpty else { return nil }
            let headerValue: String? = (row.saved && row.value.isEmpty) ? nil : row.value
            return McpHeaderInput(name: headerName, value: headerValue)
        }

        let input = McpServerInput(
            name: trimmedName,
            url: trimmedURL,
            target: target,
            allowLocal: allowLocal,
            headers: mappedHeaders
        )

        do {
            try await onSave(input)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct AccessTokenEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let endpointURL: String
    let onCreate: (AccessTokenInput) async throws -> AccessTokenCreated

    @State private var name = ""
    @State private var permissions: Set<AccessPermission> = [.read, .change]
    @State private var created: AccessTokenCreated?
    @State private var isCreating = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreate: Bool {
        !isCreating
            && !trimmedName.isEmpty
            && trimmedName.count <= McpLimits.maxAccessTokenName
            && !permissions.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                if let created {
                    Section {
                    } header: {
                        Text(
                            "Copy it now: the token is shown only this once. Anyone who has it can do what you allowed here, as you."
                        )
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .textCase(nil)
                    }

                    Section {
                        ConnectSnippetsGroup(endpointURL: endpointURL, token: created.token)
                    }
                } else {
                    Section {
                    } header: {
                        Text(
                            "Lets another tool or agent use Aven as you, through MCP. Choose what it may do."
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

                    Section("Name") {
                        TextField("Grokbot", text: $name)
                            .listRowBackground(Theme.card)
                    }

                    Section("Permissions") {
                        ForEach(AccessPermission.allCases) { permission in
                            Toggle(
                                isOn: Binding(
                                    get: { permissions.contains(permission) },
                                    set: { isOn in
                                        if isOn {
                                            permissions.insert(permission)
                                        } else {
                                            permissions.remove(permission)
                                        }
                                    }
                                )
                            ) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(permission.label)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.foreground)

                                    Text(permission.description)
                                        .font(.caption)
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                            }
                            .listRowBackground(Theme.card)
                        }
                    }
                }
            }
            .themedScreen()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(created.map { "\($0.name) is ready" } ?? "New access token")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if created != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .fontWeight(.semibold)
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            Task { await createToken() }
                        } label: {
                            if isCreating {
                                ProgressView()
                            } else {
                                Text("Create token")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(!canCreate)
                    }
                }
            }
        }
    }

    private func createToken() async {
        guard canCreate else { return }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }

        let orderedPermissions = AccessPermission.allCases.filter { permissions.contains($0) }
        do {
            created = try await onCreate(
                AccessTokenInput(name: trimmedName, permissions: orderedPermissions)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private func relativeTimeAgo(_ iso: String) -> String? {
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]

    guard let date = withFraction.date(from: iso) ?? plain.date(from: iso) else {
        return nil
    }
    return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
}
