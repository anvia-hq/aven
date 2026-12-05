import SwiftUI

/// Registration fields for the server already checked by the sign-in screen.
struct SignUpView: View {
    @Bindable var model: SignInViewModel
    let onSubmit: () async -> Void

    @FocusState private var focus: Field?
    private enum Field { case name, email, password }

    var body: some View {
        if let options = model.options {
            Section("Server") {
                Text(options.displayName)
            }
        }

        if let error = model.error {
            Section {
                NoticeBanner(tone: .error, systemImage: "exclamationmark.triangle", message: Text(error.message))
                    .accessibilityIdentifier("signUp.error.\(error.code)")
            }
        }

        Section("Account") {
            TextField("Name", text: $model.name)
                .textContentType(.name)
                .textInputAutocapitalization(.words)
                .submitLabel(.next)
                .focused($focus, equals: .name)
                .onSubmit { focus = .email }
                .accessibilityIdentifier("signUp.name")
                .disabled(model.isCreatingAccount)
            TextField("Email", text: $model.email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .accessibilityIdentifier("signUp.email")
                .disabled(model.isCreatingAccount)
            SecureField("Password", text: $model.password)
                .textContentType(.newPassword)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit(submit)
                .accessibilityIdentifier("signUp.password")
                .disabled(model.isCreatingAccount)
        }

        Section {
            Button(action: submit) {
                Group {
                    if model.isCreatingAccount {
                        ProgressView().accessibilityLabel("Creating account")
                    } else {
                        Text("Create account")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: AvenSpacing.minTapTarget)
            }
            .disabled(!model.canSignUp)
            .accessibilityIdentifier("signUp.submit")
        }
    }

    private func submit() {
        guard model.canSignUp else { return }
        focus = nil
        Task { await onSubmit() }
    }
}

#if DEBUG
#Preview("Create account") {
    let options = ServerSignInOptions(
        server: URL(string: "https://aven.example.com/api")!,
        emailLogin: true, githubLogin: true, registrationEnabled: true, version: nil
    )
    let model = SignInViewModel(service: MockSignInService(scenario: .registrationEnabled), phase: .registration(options))
    return SignInView(model: model) {}.previewChrome()
}
#endif
