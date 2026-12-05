import AvenKit
import SwiftUI

struct MembersSettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var showingInviteSheet = false
    @State private var memberToRemove: WorkspaceMember?
    @State private var statusBanner: (message: String, isError: Bool)?
    @State private var bannerDismissTask: Task<Void, Never>?

    var body: some View {
        List {
            Section {
            } header: {
                Text("People with access to this workspace.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mutedForeground)
                    .textCase(nil)
            }

            if let statusBanner {
                Section {
                    Text(statusBanner.message)
                        .font(.footnote)
                        .foregroundStyle(statusBanner.isError ? Theme.destructive : Theme.success)
                        .listRowBackground(Theme.card)
                }
            }

            if !model.membersLoaded {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading members…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            } else if model.members.isEmpty {
                Section {
                    Text("No members yet.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.vertical, 8)
                        .listRowBackground(Theme.card)
                }
            } else {
                Section {
                    ForEach(model.members) { member in
                        MemberRow(
                            member: member,
                            onCopyLink: { copyInviteLink(for: member) },
                            onRemove: { memberToRemove = member }
                        )
                        .listRowBackground(Theme.card)
                    }
                }
            }
        }
        .themedScreen()
        .navigationTitle("Members")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingInviteSheet = true
                } label: {
                    Image(systemName: "person.badge.plus")
                }
                .accessibilityLabel("Invite member")
            }
        }
        .task {
            if !model.membersLoaded {
                await refresh()
            }
        }
        .refreshable {
            await refresh()
        }
        .sheet(isPresented: $showingInviteSheet) {
            InviteMemberSheet { email, role in
                let link = try await model.inviteMember(email: email, role: role)
                UIPasteboard.general.string = link
                showStatus("Invite link for \(email) copied", isError: false)
            }
        }
        .confirmationDialog(
            memberToRemove?.status == .pending ? "Cancel invitation?" : "Remove member?",
            isPresented: Binding(
                get: { memberToRemove != nil },
                set: { if !$0 { memberToRemove = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = memberToRemove {
                Button(
                    target.status == .pending ? "Cancel invitation" : "Remove",
                    role: .destructive
                ) {
                    Task { await remove(target) }
                }
            }
            Button("Keep", role: .cancel) {
                memberToRemove = nil
            }
        } message: {
            if let target = memberToRemove {
                if target.status == .pending {
                    Text("Cancel the pending invitation for \(target.email)?")
                } else {
                    Text("Remove \(target.name) from this workspace?")
                }
            }
        }
    }

    private func refresh() async {
        do {
            try await model.loadMembers()
            if statusBanner?.isError == true {
                statusBanner = nil
            }
        } catch {
            showStatus(error.localizedDescription, isError: true)
        }
    }

    private func copyInviteLink(for member: WorkspaceMember) {
        UIPasteboard.general.string = model.inviteLink(for: member.id)
        showStatus("Invite link copied for \(member.email)", isError: false)
    }

    private func remove(_ member: WorkspaceMember) async {
        do {
            try await model.removeMember(member)
            let message =
                member.status == .pending
                ? "Invitation canceled for \(member.email)"
                : "Member removed: \(member.name)"
            showStatus(message, isError: false)
        } catch {
            showStatus(error.localizedDescription, isError: true)
        }
    }

    private func showStatus(_ message: String, isError: Bool) {
        statusBanner = (message, isError)
        bannerDismissTask?.cancel()
        if !isError {
            bannerDismissTask = Task {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                statusBanner = nil
            }
        }
    }
}

private struct MemberRow: View {
    let member: WorkspaceMember
    let onCopyLink: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            MemberAvatarView(name: member.name, imageURL: member.image)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(member.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)

                    if member.status == .pending {
                        Text("Pending")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                }

                Text("\(member.email) · \(MembersFormatting.roleLabel(member.role))")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if member.status == .pending {
                    Button(action: onCopyLink) {
                        Image(systemName: "doc.on.doc")
                            .font(.subheadline)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityLabel("Copy invite link for \(member.email)")
                }

                if member.role != "owner" {
                    Button(role: .destructive, action: onRemove) {
                        Image(systemName: "trash")
                            .font(.subheadline)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.mutedForeground)
                    .accessibilityLabel("Remove \(member.name)")
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct MemberAvatarView: View {
    let name: String
    let imageURL: String?

    var body: some View {
        Group {
            if let imageURL, let url = URL(string: imageURL) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: 28, height: 28)
        .clipShape(Circle())
    }

    private var fallback: some View {
        Circle()
            .fill(Theme.secondary)
            .overlay {
                Text(MembersFormatting.initials(for: name))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.mutedForeground)
            }
    }
}

private struct InviteMemberSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onInvite: (String, String) async throws -> Void

    @State private var email = ""
    @State private var role = "member"
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("name@company.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .listRowBackground(Theme.card)

                    Picker("Role", selection: $role) {
                        ForEach(MembersFormatting.invitableRoles, id: \.self) { item in
                            Text(MembersFormatting.roleLabel(item)).tag(item)
                        }
                    }
                    .listRowBackground(Theme.card)
                } header: {
                    Text("They'll get an email with a link to join.")
                        .textCase(nil)
                        .foregroundStyle(Theme.mutedForeground)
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
            .navigationTitle("Invite a member")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Send invite")
                        }
                    }
                    .disabled(trimmedEmail.isEmpty || isSubmitting)
                }
            }
        }
    }

    private func submit() async {
        guard !trimmedEmail.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }
        do {
            try await onInvite(trimmedEmail, role)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
