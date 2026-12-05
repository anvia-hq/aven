import AvenKit
import SwiftUI

struct WebhooksSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var showingNewWebhook = false
    @State private var webhookToDelete: Webhook?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
            } header: {
                Text(
                    "Get reports from other services to your main bot. It decides what each one needs, and starts a thread only when the issue must be verified."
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

            if !model.webhooksLoaded {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading webhooks…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            } else {
                Section {
                    if model.webhooks.isEmpty {
                        Text(
                            "No webhooks yet. Make one for each service that should reach your main bot."
                        )
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.vertical, 8)
                        .listRowBackground(Theme.card)
                    } else {
                        ForEach(model.webhooks) { webhook in
                            WebhookRow(
                                webhook: webhook,
                                onToggle: { enabled in
                                    Task { await setEnabled(webhook, enabled: enabled) }
                                },
                                onDelete: {
                                    webhookToDelete = webhook
                                }
                            )
                            .listRowBackground(Theme.card)
                        }
                    }
                }

                Section {
                    Text(
                        "Every delivery goes to your main bot, never to another bot and never straight into a thread. It identifies the source and looks up the matching project and related threads. If the report is incomplete or clearly not an issue, it says so and stops. If it needs verifying, it starts a thread in the right project whose only job is to reproduce or confirm the issue, and summarizes the result for you when that thread finishes. It does not ask for a patch or a pull request unless you say so."
                    )
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.card)
                } header: {
                    Text("What happens to a delivery")
                }
            }
        }
        .themedScreen()
        .navigationTitle("Webhooks")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingNewWebhook = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New webhook")
            }
        }
        .task {
            if !model.webhooksLoaded {
                await refresh()
            }
        }
        .refreshable {
            await refresh()
        }
        .sheet(isPresented: $showingNewWebhook) {
            NewWebhookSheet(
                addressFor: { created in
                    model.webhookAddress(for: created.urlPath)
                },
                onCreate: { name in
                    let created = try await model.createWebhook(name: name)
                    errorMessage = nil
                    return created
                }
            )
        }
        .confirmationDialog(
            "Remove webhook?",
            isPresented: Binding(
                get: { webhookToDelete != nil },
                set: { if !$0 { webhookToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = webhookToDelete {
                Button("Remove", role: .destructive) {
                    Task { await removeWebhook(target) }
                }
            }
            Button("Cancel", role: .cancel) {
                webhookToDelete = nil
            }
        } message: {
            if let target = webhookToDelete {
                Text("\"\(target.name)\" will stop accepting deliveries.")
            }
        }
    }

    private func refresh() async {
        do {
            try await model.loadWebhooks()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func setEnabled(_ webhook: Webhook, enabled: Bool) async {
        do {
            try await model.setWebhookEnabled(webhook, enabled: enabled)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func removeWebhook(_ webhook: Webhook) async {
        webhookToDelete = nil
        do {
            try await model.deleteWebhook(webhook)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct WebhookRow: View {
    let webhook: Webhook
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(webhook.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)

                    if webhook.lastStatus == .failed {
                        Text("Failed")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.destructive)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.destructive.opacity(0.14), in: Capsule())
                    }

                    if !webhook.enabled {
                        Text("Off")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.mutedForeground)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.secondary, in: Capsule())
                    }
                }

                Text("/api\(webhook.path)/…")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(lastDeliveryText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground)
            }

            Spacer(minLength: 8)

            Toggle(
                "Use \(webhook.name)",
                isOn: Binding(
                    get: { webhook.enabled },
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
            .accessibilityLabel("Remove \(webhook.name)")
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: onDelete) {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    private var lastDeliveryText: String {
        guard let lastDeliveryAt = webhook.lastDeliveryAt,
              let rel = webhookRelativeTimeAgo(lastDeliveryAt)
        else {
            return "No deliveries yet"
        }

        switch webhook.lastStatus {
        case .delivered:
            return "Sent to your main bot \(rel)"
        case .busy:
            return "Your main bot was busy \(rel)"
        case .failed, nil:
            return "Could not be sent \(rel)"
        }
    }
}

private struct NewWebhookSheet: View {
    @Environment(\.dismiss) private var dismiss

    let addressFor: (WebhookCreated) -> String
    let onCreate: (String) async throws -> WebhookCreated

    @State private var name = ""
    @State private var created: WebhookCreated?
    @State private var isCreating = false
    @State private var copied = false
    @State private var errorMessage: String?

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreate: Bool {
        !isCreating && !trimmedName.isEmpty && trimmedName.count <= WebhookLimits.maxName
    }

    var body: some View {
        NavigationStack {
            List {
                if let created {
                    let address = addressFor(created)

                    Section {
                    } header: {
                        Text(
                            "Paste this address into the service that sends the webhook. It is shown only this once: anyone who has it can wake your main bot. If you lose it, remove this webhook and make another."
                        )
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                        .textCase(nil)
                    }

                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(address)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(Theme.foreground)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)

                            Button {
                                UIPasteboard.general.string = address
                                copied = true
                                Task {
                                    try? await Task.sleep(for: .seconds(1.5))
                                    copied = false
                                }
                            } label: {
                                Label(
                                    copied ? "Copied" : "Copy address",
                                    systemImage: copied ? "checkmark" : "doc.on.doc"
                                )
                                .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Theme.card)
                    } header: {
                        Text("Webhook address")
                    } footer: {
                        (Text("A sender that cannot take the token in the URL can post to ")
                            + Text("/api\(created.path)")
                                .font(.system(.footnote, design: .monospaced))
                            + Text(" with the header ")
                            + Text("x-aven-webhook-token")
                                .font(.system(.footnote, design: .monospaced))
                            + Text(" set to ")
                            + Text(created.token)
                                .font(.system(.footnote, design: .monospaced))
                            + Text("."))
                    }
                } else {
                    Section {
                    } header: {
                        Text(
                            "Everything that arrives at this address is handed to your main bot. It looks up the matching project and decides what to do."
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
                        TextField("GitHub issues", text: $name)
                            .submitLabel(.done)
                            .onSubmit {
                                Task { await submit() }
                            }
                            .listRowBackground(Theme.card)
                    }
                }
            }
            .themedScreen()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(created.map { "\($0.name) is ready" } ?? "New webhook")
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
                            Task { await submit() }
                        } label: {
                            if isCreating {
                                ProgressView()
                            } else {
                                Text("Create webhook")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(!canCreate)
                    }
                }
            }
        }
    }

    private func submit() async {
        guard canCreate else { return }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }

        do {
            created = try await onCreate(trimmedName)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private func webhookRelativeTimeAgo(_ iso: String) -> String? {
    let withFraction = ISO8601DateFormatter()
    withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]

    guard let date = withFraction.date(from: iso) ?? plain.date(from: iso) else {
        return nil
    }
    return RelativeDateTimeFormatter().localizedString(for: date, relativeTo: Date())
}
