import SwiftUI

struct ServerPicker: View {
    let model: ServerProfilesViewModel
    var allowsDismissal = true

    @Environment(\.dismiss) private var dismiss
    @State private var signIn: SignInViewModel?
    @State private var signInProfile: ServerProfile?
    @State private var confirmation: Confirmation?

    private struct Confirmation: Identifiable {
        let action: ServerProfilesViewModel.Action
        let profile: ServerProfile
        var id: URL { profile.id }

        var title: String {
            action == .signOut ? "Sign out of \(profile.name)?" : "Remove \(profile.name)?"
        }

        var message: String {
            action == .signOut
                ? "You’ll need to sign in again to use this server. Agents keep running."
                : "This removes the profile from this iPhone. You can add the server again."
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if model.profiles.isEmpty {
                        Text("No servers saved. Add a server to get started.")
                            .foregroundStyle(Color.aven.foregroundSoft)
                            .accessibilityIdentifier("serverPicker.empty")
                    }
                    ForEach(model.profiles) { profile in
                        profileRow(profile)
                    }
                }
                .listRowBackground(Color.aven.card)

                if let progress = model.progress {
                    Section {
                        ProgressView(progress)
                            .accessibilityIdentifier("serverPicker.progress")
                    }
                    .listRowBackground(Color.aven.card)
                } else if let failure = model.failure {
                    Section {
                        NoticeBanner(
                            tone: .warning, systemImage: "exclamationmark.triangle",
                            message: Text(failure.message), action: recoveryAction(failure.recovery),
                            messageIdentifier: "serverPicker.error"
                        )
                    }
                    .listRowBackground(Color.aven.card)
                }

                Section {
                    Button {
                        startSignIn()
                    } label: {
                        Label("Add server", systemImage: "plus")
                            .frame(minHeight: AvenSpacing.minTapTarget)
                    }
                    .disabled(model.progress != nil)
                    .accessibilityIdentifier("serverPicker.add")
                }
                .listRowBackground(Color.aven.card)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle("Servers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if allowsDismissal {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .disabled(model.progress != nil)
                    }
                }
            }
            .alert(item: $confirmation) { request in
                Alert(
                    title: Text(request.title), message: Text(request.message),
                    primaryButton: .destructive(Text(request.action.title)) {
                        Task { await model.manage(request.action, profile: request.profile) }
                    },
                    secondaryButton: .cancel()
                )
            }
        }
        .interactiveDismissDisabled(model.progress != nil)
        .sheet(
            isPresented: Binding(
                get: { signIn != nil },
                set: { if !$0 { signIn = nil } }
            )
        ) {
            if let signIn {
                SignInView(model: signIn, locksServer: signInProfile != nil) {
                    guard self.signIn === signIn, let options = signIn.options else { return }
                    model.completeSignIn(options, email: signIn.email, profile: signInProfile)
                }
            }
        }
        .accessibilityIdentifier("serverPicker")
    }

    private func startSignIn(for profile: ServerProfile? = nil) {
        let service: any SignInService
        if let profile {
            guard let targetedService = model.signInService(for: profile) else { return }
            service = targetedService
        } else {
            service = model.signInService
        }
        signInProfile = profile
        signIn = SignInViewModel(service: service, server: profile?.url.absoluteString ?? "")
    }

    private func recoveryAction(_ recovery: ServerProfilesViewModel.Failure.Recovery?) -> NoticeBanner.Action? {
        switch recovery {
        case .signIn(let profile):
            .init(title: "Sign in", identifier: "serverPicker.recoverSignIn") { startSignIn(for: profile) }
        case .retry(let action, let profile):
            .init(title: "Try again", identifier: "serverPicker.retry") {
                confirmation = Confirmation(action: action, profile: profile)
            }
        case nil:
            nil
        }
    }

    private func profileRow(_ profile: ServerProfile) -> some View {
        let identifier = "serverProfile.\(profile.id.absoluteString)"
        return HStack(spacing: AvenSpacing.xs) {
            profileSelection(profile)
                .accessibilityIdentifier(identifier)

            Menu {
                if profile.status == .authExpired {
                    Button("Sign in", systemImage: "key") { startSignIn(for: profile) }
                } else {
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmation = Confirmation(action: .signOut, profile: profile)
                    }
                }
                Button("Remove", systemImage: "trash", role: .destructive) {
                    confirmation = Confirmation(action: .remove, profile: profile)
                }
            } label: {
                Label("Manage \(profile.name)", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: AvenSpacing.minTapTarget, minHeight: AvenSpacing.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(model.progress != nil)
            .accessibilityIdentifier("manage.\(identifier)")
        }
    }

    @ViewBuilder
    private func profileSelection(_ profile: ServerProfile) -> some View {
        if model.activeID == profile.id {
            profileLabel(profile, isActive: true)
                .accessibilityAddTraits(.isSelected)
        } else {
            Button {
                Task { await model.select(profile) }
            } label: {
                profileLabel(profile, isActive: false)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.progress != nil)
        }
    }

    private func profileLabel(_ profile: ServerProfile, isActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
            Text(profile.name)
                .font(Font.aven.panelTitle)
                .foregroundStyle(Color.aven.foreground)
            Text(profile.address)
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.foregroundSoft)
            Label(profile.statusLabel, systemImage: statusIcon(profile.status))
                .font(Font.aven.caption)
                .foregroundStyle(profile.status.tint)
            if isActive {
                Label("Active", systemImage: "checkmark.circle.fill")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.foregroundSoft)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, AvenSpacing.xxs)
        .frame(maxWidth: .infinity, minHeight: AvenSpacing.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func statusIcon(_ status: HostConnectionState) -> String {
        switch status {
        case .online: "wifi"
        case .offline: "wifi.slash"
        case .connecting: "arrow.clockwise"
        case .authExpired: "key.slash"
        case .incompatible: "exclamationmark.triangle"
        }
    }
}

#if DEBUG
@MainActor
private func previewProfiles(includesSecondary: Bool, includesUnavailable: Bool) -> some View {
    let model = MockServerProfiles.make(
        primary: DependencyContainer(avenService: PreviewData.service()), latency: .zero,
        includesSecondary: includesSecondary, includesUnavailable: includesUnavailable)
    return ServerPicker(model: model)
        .previewChrome()
}

#Preview("One server") {
    previewProfiles(includesSecondary: false, includesUnavailable: false)
}

#Preview("Two servers") {
    previewProfiles(includesSecondary: true, includesUnavailable: false)
}

#Preview("Sign-in required, AX3") {
    previewProfiles(includesSecondary: false, includesUnavailable: true)
        .dynamicTypeSize(.accessibility3)
}
#endif
