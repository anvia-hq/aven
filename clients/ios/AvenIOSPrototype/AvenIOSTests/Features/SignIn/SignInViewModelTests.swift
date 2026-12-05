import Foundation
import Testing

@testable import AvenIOS

@MainActor
@Suite("SignInViewModel")
struct SignInViewModelTests {
    private let server = StubServer()

    private func remoteModel() -> SignInViewModel {
        SignInViewModel(service: RemoteAvenService(store: InMemoryCredentialStore(), session: StubServer.session))
    }

    private func mockModel(_ scenario: MockScenario = .signedOut) -> SignInViewModel {
        SignInViewModel(service: MockSignInService(scenario: scenario, latency: .zero))
    }

    // MARK: Server step

    @Test func continueNeedsAnAddress() {
        let model = mockModel()
        #expect(!model.canContinue)
        #expect(model.continueHint != nil)
        model.server = "aven.example.com"
        #expect(model.canContinue)
        #expect(model.continueHint == nil)
    }

    @Test func emailServerMovesToTheAccountStep() async {
        server.respond(
            "GET /platform/config", json: ["registrationEnabled": true, "githubLogin": true, "emailLogin": true, "version": "0.42.0"])
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        #expect(model.options?.version == "0.42.0")
        guard case .account = model.phase else {
            Issue.record("Expected the account step, got \(model.phase)")
            return
        }
        #expect(model.error == nil)
    }

    @Test func gitHubOnlyServerExplainsInsteadOfAskingForAPassword() async {
        server.respond("GET /platform/config", json: ["registrationEnabled": false, "githubLogin": true, "emailLogin": false])
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        guard case .emailSignInOff(let options) = model.phase else {
            Issue.record("Expected email sign-in off, got \(model.phase)")
            return
        }
        #expect(options.githubLogin)
        #expect(!model.canSignIn)
    }

    @Test func unreachableServerStaysOnTheAddressStepWithAReason() async {
        server.fail("GET /platform/config", with: URLError(.cannotConnectToHost))
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        #expect(model.phase == .server)
        #expect(model.error == .serverUnreachable)
        #expect(SignInProblem(.serverUnreachable).title == "Can't reach this server")
    }

    @Test func invalidAddressIsExplained() async {
        let model = mockModel()
        model.server = "https://"
        await model.checkServer()
        #expect(model.phase == .server)
        #expect(model.error == .invalidServerAddress)
    }

    @Test func changeServerGoesBackAndForgetsThePassword() async {
        let model = mockModel()
        model.server = "aven.example.com"
        await model.checkServer()
        model.email = "me@example.com"
        model.password = "secret"
        model.changeServer()
        #expect(model.phase == .server)
        #expect(model.password.isEmpty)
        #expect(model.email == "me@example.com")
    }

    // MARK: Account step

    @Test func signInNeedsEmailAndPassword() async {
        let model = mockModel()
        model.server = "aven.example.com"
        await model.checkServer()
        #expect(!model.canSignIn)
        #expect(model.signInHint != nil)
        model.email = "me@example.com"
        #expect(!model.canSignIn)
        model.password = "secret"
        #expect(model.canSignIn)
        #expect(model.signInHint == nil)
    }

    @Test func successClearsThePassword() async {
        server.respond("GET /platform/config", json: ["registrationEnabled": false, "githubLogin": false, "emailLogin": true])
        server.respond("POST /auth/sign-in/email", headers: ["set-auth-token": "tok"], json: ["user": ["id": "u"]])
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        model.email = "me@example.com"
        model.password = "secret"
        #expect(await model.signIn())
        #expect(model.password.isEmpty)
        #expect(model.error == nil)
        #expect(!model.isSigningIn)
    }

    @Test func failureShowsWhyAndKeepsTheForm() async {
        server.respond("GET /platform/config", json: ["registrationEnabled": false, "githubLogin": false, "emailLogin": true])
        server.respond("POST /auth/sign-in/email", status: 401, text: "Invalid email or password")
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        model.email = "me@example.com"
        model.password = "wrong"
        #expect(!(await model.signIn()))
        #expect(model.error == .wrongCredentials)
        #expect(model.password == "wrong")
        #expect(!model.isSigningIn)
        guard case .account = model.phase else {
            Issue.record("Expected to stay on the account step, got \(model.phase)")
            return
        }
    }

    @Test func closedRegistrationKeepsTheUserOnSignIn() async {
        let model = mockModel(.signedOut)
        model.server = "aven.example.com"
        await model.checkServer()
        #expect(!model.canOpenSignUp)
        model.openSignUp()
        #expect(!model.showsSignUp)
    }

    @Test func registrationShowsServerValidationAndStoresTheSessionAfterRetry() async throws {
        server.respond("GET /platform/config", json: ["registrationEnabled": true, "githubLogin": false, "emailLogin": true])
        server.respond(
            "POST /auth/sign-up/email", status: 422,
            json: [
                "code": "USER_ALREADY_EXISTS", "message": "An account already uses this email.",
            ])
        let store = InMemoryCredentialStore()
        let model = SignInViewModel(service: RemoteAvenService(store: store, session: StubServer.session))
        model.server = server.address
        await model.checkServer()
        #expect(model.canOpenSignUp)
        model.openSignUp()
        #expect(!model.canSignUp)
        model.name = " Demo Reviewer "
        model.email = "used@example.com"
        model.password = "TestPassword9"
        #expect(!(await model.signUp()))
        #expect(model.error?.message == "An account already uses this email.")
        #expect(model.showsSignUp)
        #expect(model.password == "TestPassword9")
        #expect(store.load() == nil)

        server.respond("POST /auth/sign-up/email", headers: ["set-auth-token": "test-token"], json: ["user": ["id": "demo"]])
        model.email = " new@example.com "
        #expect(await model.signUp())
        #expect(model.password.isEmpty)
        #expect(store.load() == AvenCredentials(server: server.url, token: "test-token"))
        let request = try #require(server.requests.last)
        let body = try #require(request.bodyData)
        #expect(request.url?.path() == "/api/auth/sign-up/email")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(
            try JSONDecoder().decode([String: String].self, from: body) == [
                "name": "Demo Reviewer", "email": "new@example.com", "password": "TestPassword9",
            ])
    }

    @Test func registrationWithoutASessionReturnsToSignIn() async {
        server.respond("GET /platform/config", json: ["registrationEnabled": true, "githubLogin": false, "emailLogin": true])
        server.respond("POST /auth/sign-up/email", json: ["user": ["id": "demo"]])
        let model = remoteModel()
        model.server = server.address
        await model.checkServer()
        model.openSignUp()
        model.name = "Demo Reviewer"
        model.email = "new@example.com"
        model.password = "TestPassword9"

        #expect(!(await model.signUp()))
        #expect(model.accountCreated)
        #expect(!model.showsSignUp)
        #expect(!model.canOpenSignUp)
        #expect(model.email == "new@example.com")
        #expect(model.password.isEmpty)
    }
}
