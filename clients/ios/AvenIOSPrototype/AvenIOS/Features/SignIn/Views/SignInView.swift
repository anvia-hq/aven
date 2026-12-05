import SwiftUI

/// Signs in to an Aven server (PRD F-01, F-01a, F-02; native client contract: email sign-in,
/// bearer token in the Keychain). Two steps: the server address, checked against
/// `/platform/config`, then email and password. Runs on a real server or on `MockSignInService`.
struct SignInView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var model: SignInViewModel
    @State private var githubTask: Task<Void, Never>?
    @FocusState private var focus: Field?
    let onSignedIn: () -> Void
    private let locksServer: Bool

    private enum Field { case server, email, password }

    init(service: any SignInService, onSignedIn: @escaping () -> Void) {
        self.init(model: SignInViewModel(service: service), onSignedIn: onSignedIn)
    }

    init(model: SignInViewModel, locksServer: Bool = false, onSignedIn: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onSignedIn = onSignedIn
        self.locksServer = locksServer
    }

    var body: some View {
        NavigationStack {
            Form {
                switch model.phase {
                case .server, .checkingServer:
                    serverStep
                case .account(let options), .signingIn(let options), .signingInWithGitHub(let options):
                    checkedServer(options)
                    if options.nativeGitHubLogin {
                        if let error = model.error { problem(error) }
                        githubStep
                    }
                    if options.emailLogin { accountStep }
                case .registration, .creatingAccount:
                    SignUpView(model: model, onSubmit: signUp)
                case .emailSignInOff(let options):
                    checkedServer(options)
                    emailSignInOff(options)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle(model.showsSignUp ? "Create account" : "Sign in to Aven")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: model.phase) { old, new in
                // After the server check, carry on typing in the email field.
                if case .account(let options) = new, old == .checkingServer {
                    focus = options.nativeGitHubLogin ? nil : .email
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if model.showsSignUp {
                        Button("Back") { model.returnToSignIn() }
                            .accessibilityLabel("Back to sign in")
                            .accessibilityIdentifier("signUp.back")
                            .disabled(model.isCreatingAccount)
                    } else {
                        Button("Close") { dismiss() }
                            .disabled(model.isSigningInWithGitHub)
                    }
                }
            }
        }
        .interactiveDismissDisabled(model.isCreatingAccount || model.isSigningInWithGitHub)
        .onDisappear { githubTask?.cancel() }
        .accessibilityIdentifier(model.showsSignUp ? "signUpSheet" : "signInSheet")
    }

    // MARK: - Server step

    @ViewBuilder
    private var serverStep: some View {
        let isChecking = model.phase == .checkingServer

        Section {
            TextField("aven.example.com", text: $model.server)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.continue)
                .focused($focus, equals: .server)
                .onSubmit { Task { await model.checkServer() } }
                .disabled(isChecking || locksServer)
                .accessibilityIdentifier("signIn.server")
        } header: {
            Text("Server")
        } footer: {
            Text("The address of your Aven server, for example aven.example.com or 192.168.1.20:8000.")
        }

        if let error = model.error {
            problem(error)
        }

        Section {
            Button {
                Task { await model.checkServer() }
            } label: {
                buttonLabel("Continue", isBusy: isChecking)
            }
            .disabled(!model.canContinue)
            .accessibilityHint(model.continueHint ?? "")
            .accessibilityIdentifier("signIn.continue")
        }
    }

    /// The checked server, with a way back to the address step.
    private func checkedServer(_ options: ServerSignInOptions) -> some View {
        Section("Server") {
            HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(options.displayName)
                        .foregroundStyle(Color.aven.foreground)
                    if let version = options.version {
                        Text("Version \(version)")
                            .font(Font.aven.meta)
                            .foregroundStyle(Color.aven.mutedForeground)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                if !locksServer {
                    Button("Change") { model.changeServer() }
                        .disabled(model.isSigningIn || model.isSigningInWithGitHub)
                        .accessibilityLabel("Change server")
                        .accessibilityIdentifier("signIn.changeServer")
                }
            }
        }
    }

    // MARK: - Account step

    @ViewBuilder
    private var accountStep: some View {
        if model.accountCreated {
            Section {
                NoticeBanner(
                    tone: .info,
                    systemImage: "checkmark.circle",
                    message: Text("Your account was created. Sign in to continue.")
                )
            }
        }
        Section("Account") {
            TextField("Email", text: $model.email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .disabled(model.isSigningIn || model.isSigningInWithGitHub)
                .accessibilityIdentifier("signIn.email")
            SecureField("Password", text: $model.password)
                .textContentType(.password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { Task { await signIn() } }
                .disabled(model.isSigningIn || model.isSigningInWithGitHub)
                .accessibilityIdentifier("signIn.password")
        }

        if let error = model.error, model.options?.nativeGitHubLogin != true {
            problem(error)
        }

        Section {
            Button {
                Task { await signIn() }
            } label: {
                buttonLabel("Sign in", isBusy: model.isSigningIn)
            }
            .disabled(!model.canSignIn)
            .accessibilityHint(model.signInHint ?? "")
            .accessibilityIdentifier("signIn.submit")
            if model.canOpenSignUp {
                Button("Create account") {
                    focus = nil
                    model.openSignUp()
                }
                .frame(minHeight: AvenSpacing.minTapTarget)
                .accessibilityIdentifier("signIn.createAccount")
            }
        }
    }

    private var githubStep: some View {
        Section {
            if model.isSigningInWithGitHub {
                ProgressView("Signing in with GitHub…")
                    .accessibilityIdentifier("signIn.githubProgress")
                Button("Cancel", role: .cancel) { githubTask?.cancel() }
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .accessibilityIdentifier("signIn.githubCancel")
            } else {
                Button {
                    guard githubTask == nil else { return }
                    focus = nil
                    githubTask = Task {
                        let signedIn = await model.signInWithGitHub()
                        githubTask = nil
                        if signedIn {
                            onSignedIn()
                            dismiss()
                        }
                    }
                } label: {
                    buttonLabel("Continue with GitHub", isBusy: false)
                }
                .disabled(model.isSigningIn)
                .accessibilityIdentifier("signIn.github")
            }
        }
    }

    // MARK: - Email sign-in off (F-01a)

    @ViewBuilder
    private func emailSignInOff(_ options: ServerSignInOptions) -> some View {
        Section {
            VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                Label {
                    Text(options.githubLogin ? "This server uses GitHub sign-in" : "This server has email sign-in turned off")
                        .font(Font.aven.panelTitle)
                        .foregroundStyle(Color.aven.foreground)
                } icon: {
                    Image(systemName: "person.badge.key")
                        .foregroundStyle(Color.aven.warning)
                }
                Text(
                    options.githubLogin
                        ? "The app can't sign in with GitHub yet. Sign in on the web, or ask the server's admin to turn on email sign-in."
                        : "Ask the server's admin how to sign in, or use Aven on the web."
                )
                .font(Font.aven.body)
                .foregroundStyle(Color.aven.mutedForeground)
            }
            .padding(.vertical, AvenSpacing.xxs)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("signIn.emailSignInOff")
        }

        Section {
            Button {
                openURL(options.webURL)
            } label: {
                Label("Open \(options.displayName) in the browser", systemImage: "safari")
                    .frame(minHeight: AvenSpacing.minTapTarget)
            }
            .accessibilityIdentifier("signIn.openWeb")
            if !locksServer {
                Button("Use another server") { model.changeServer() }
                    .frame(minHeight: AvenSpacing.minTapTarget)
            }
        }
    }

    // MARK: - Shared

    /// Explains a failure: what happened and, where it helps, what to try.
    private func problem(_ error: AvenError) -> some View {
        let problem = SignInProblem(error)
        return Section {
            VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
                Label {
                    Text(problem.title)
                        .font(Font.aven.panelTitle)
                        .foregroundStyle(Color.aven.foreground)
                } icon: {
                    Image(systemName: problem.symbolName)
                        .foregroundStyle(Color.aven.destructive)
                }
                Text(problem.message)
                    .font(Font.aven.body)
                    .foregroundStyle(Color.aven.foregroundSoft)
                if let hint = problem.hint {
                    Text(hint)
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
            }
            .padding(.vertical, AvenSpacing.xxs)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("signIn.error.\(problem.code)")
        }
    }

    private func buttonLabel(_ title: LocalizedStringKey, isBusy: Bool) -> some View {
        HStack {
            Spacer()
            if isBusy {
                ProgressView()
                    .accessibilityLabel("Working")
            } else {
                Text(title)
            }
            Spacer()
        }
        .frame(minHeight: AvenSpacing.minTapTarget)
    }

    private func signIn() async {
        if await model.signIn() {
            onSignedIn()
            dismiss()
        }
    }

    private func signUp() async {
        if await model.signUp() {
            onSignedIn()
            dismiss()
        }
    }
}

/// How the sign-in screen words a failure.
struct SignInProblem: Equatable {
    /// The error's code, for tests and logs; never shown.
    let code: String
    let title: String
    let message: String
    let hint: String?
    let symbolName: String

    init(_ error: AvenError) {
        code = error.code
        switch error.code {
        case AvenError.serverUnreachable.code, AvenError.hostUnreachable.code:
            title = "Can't reach this server"
            message = "Check the address and your connection."
            hint =
                "A server on your own computer is only reachable on the same network: use its local address, "
                + "for example 192.168.1.20:8000. Servers on Aven Cloud work from anywhere."
            symbolName = "wifi.exclamationmark"
        case AvenError.incompatibleServer.code:
            title = "This server's version isn't supported"
            message = error.message
            hint = nil
            symbolName = "exclamationmark.triangle"
        case AvenError.invalidServerAddress.code:
            title = "Check the address"
            message = error.message
            hint = "Type the server's host name, for example aven.example.com."
            symbolName = "link"
        case AvenError.wrongCredentials.code:
            title = "Couldn't sign in"
            message = error.message
            hint = nil
            symbolName = "key.slash"
        case AvenError.githubSignInFailed.code, AvenError.githubSignInUnavailable.code:
            title = "Couldn't sign in with GitHub"
            message = error.message
            hint = nil
            symbolName = "key.slash"
        default:
            title = "Something went wrong"
            message = error.message
            hint = nil
            symbolName = "exclamationmark.triangle"
        }
    }
}

#if DEBUG
private enum SignInPreview {
    static let options = ServerSignInOptions(
        server: URL(string: "https://aven.example.com/api")!,
        emailLogin: true, githubLogin: true, registrationEnabled: true, version: "0.42.0"
    )
    static let githubOnly = ServerSignInOptions(
        server: URL(string: "https://aven.example.com/api")!,
        emailLogin: false, githubLogin: true, registrationEnabled: false, version: "0.42.0"
    )
    static let nativeGitHub = ServerSignInOptions(
        server: URL(string: "https://aven.example.com/api")!,
        emailLogin: true, githubLogin: true, registrationEnabled: false, version: "0.42.0", nativeGitHubLogin: true
    )
    static let nativeGitHubOnly = ServerSignInOptions(
        server: URL(string: "https://aven.example.com/api")!,
        emailLogin: false, githubLogin: true, registrationEnabled: false, version: "0.42.0", nativeGitHubLogin: true
    )

    @MainActor
    static func sheet(_ model: SignInViewModel) -> some View {
        Color.clear
            .sheet(isPresented: .constant(true)) { SignInView(model: model) {} }
            .previewChrome()
    }

    @MainActor
    static func model(
        server: String = "aven.example.com", email: String = "", phase: SignInViewModel.Phase = .server, error: AvenError? = nil
    ) -> SignInViewModel {
        SignInViewModel(
            service: MockSignInService(scenario: .signedOut, githubSignIn: .available),
            server: server, email: email, phase: phase, error: error)
    }
}

#Preview("Server address") {
    SignInPreview.sheet(SignInPreview.model(server: ""))
}

#Preview("Checking server") {
    SignInPreview.sheet(SignInPreview.model(phase: .checkingServer))
}

#Preview("Server unreachable") {
    SignInPreview.sheet(SignInPreview.model(server: "192.168.1.20:8000", error: .serverUnreachable))
}

#Preview("Server not supported") {
    SignInPreview.sheet(SignInPreview.model(error: .incompatibleServer))
}

#Preview("Account") {
    SignInPreview.sheet(SignInPreview.model(email: "me@example.com", phase: .account(SignInPreview.options)))
}

#Preview("Wrong password") {
    SignInPreview.sheet(
        SignInPreview.model(email: "me@example.com", phase: .account(SignInPreview.options), error: .wrongCredentials))
}

#Preview("Signing in") {
    SignInPreview.sheet(SignInPreview.model(email: "me@example.com", phase: .signingIn(SignInPreview.options)))
}

#Preview("GitHub only") {
    SignInPreview.sheet(SignInPreview.model(phase: .emailSignInOff(SignInPreview.githubOnly)))
}

#Preview("Native GitHub and email") {
    SignInPreview.sheet(SignInPreview.model(phase: .account(SignInPreview.nativeGitHub)))
}

#Preview("Native GitHub only") {
    SignInPreview.sheet(SignInPreview.model(phase: .account(SignInPreview.nativeGitHubOnly)))
}

#Preview("Server unreachable, AX3") {
    SignInPreview.sheet(SignInPreview.model(server: "192.168.1.20:8000", error: .serverUnreachable))
        .dynamicTypeSize(.accessibility3)
}
#endif
