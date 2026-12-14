import Foundation
import Observation

struct ServerProfile: Identifiable {
    let url: URL
    let name: String
    var status: HostConnectionState

    var id: URL { url }
    var address: String { ServerSignInOptions.legacy(server: url).webURL.absoluteString }

    var statusLabel: String {
        status == .authExpired ? "Sign-in required" : status.label.capitalized
    }
}

@MainActor
@Observable
final class ServerProfilesViewModel {
    struct Entry {
        var profile: ServerProfile
        let container: DependencyContainer
    }

    enum Action: Equatable {
        case signOut
        case remove

        var title: String { self == .signOut ? "Sign out" : "Remove" }
    }

    struct Failure {
        enum Recovery {
            case signIn(ServerProfile)
            case retry(Action, ServerProfile)
        }

        let message: String
        var recovery: Recovery?
    }

    private var entries: [Entry]
    private(set) var activeID: ServerProfile.ID?
    private(set) var contextRevision = 0
    private(set) var progress: String?
    private(set) var failure: Failure?
    let signInService: any SignInService
    private let makeAddedEntry: (ServerSignInOptions, String) -> Entry
    private let manageSession: (Action, ServerProfile) async throws -> Void

    init(
        active: Entry,
        others: [Entry],
        signInService: any SignInService,
        makeAddedEntry: @escaping (ServerSignInOptions, String) -> Entry,
        manageSession: @escaping (Action, ServerProfile) async throws -> Void
    ) {
        entries = [active] + others
        activeID = active.profile.id
        self.signInService = signInService
        self.makeAddedEntry = makeAddedEntry
        self.manageSession = manageSession
    }

    var profiles: [ServerProfile] { entries.map(\.profile) }
    var active: Entry? { activeID.flatMap(entry(for:)) }

    func entry(for id: ServerProfile.ID) -> Entry? {
        entries.first { $0.profile.id == id }
    }

    func select(_ profile: ServerProfile) async {
        guard progress == nil, profile.id != activeID,
            let entry = entries.first(where: { $0.profile.id == profile.id })
        else { return }

        if entry.profile.status == .authExpired {
            requireSignIn(entry.profile)
            return
        }

        progress = "Switching to \(profile.name)…"
        failure = nil
        defer { progress = nil }

        do {
            let host = try await entry.container.avenService.currentHost()
            try Task.checkCancellation()
            guard let host else { throw AvenError.signedOut }
            guard host.connectionState == .online else { throw AvenError.hostUnreachable }
            activate(profile.id)
        } catch {
            guard !Task.isCancelled else { return }
            let error = error as? AvenError
            if error == .signedOut || error == .sessionExpired {
                requireSignIn(profile)
            } else {
                failure = Failure(message: "Couldn't switch to \(profile.name). \(error?.message ?? AvenError.unknown.message)")
            }
        }
    }

    func manage(_ action: Action, profile: ServerProfile) async {
        guard progress == nil, let index = entries.firstIndex(where: { $0.profile.id == profile.id }),
            action == .remove || entries[index].profile.status != .authExpired
        else { return }

        progress = action == .signOut ? "Signing out of \(profile.name)…" : "Removing \(profile.name)…"
        failure = nil
        defer { progress = nil }

        do {
            try await manageSession(action, profile)
            switch action {
            case .signOut: entries[index].profile.status = .authExpired
            case .remove: entries.remove(at: index)
            }
            if profile.id == activeID { activate(nil) }
        } catch {
            guard !Task.isCancelled else { return }
            let verb = action == .signOut ? "sign out of" : "remove"
            let message = (error as? AvenError)?.message ?? AvenError.unknown.message
            failure = Failure(message: "Couldn't \(verb) \(profile.name). \(message)", recovery: .retry(action, profile))
        }
    }

    func signInService(for profile: ServerProfile) -> (any SignInService)? {
        entries.first { $0.profile.id == profile.id && $0.profile.status == .authExpired }?.container.signInService
    }

    func completeSignIn(_ options: ServerSignInOptions, email: String, profile: ServerProfile?) {
        guard progress == nil else { return }
        if let profile {
            guard profile.id == options.server, let index = entries.firstIndex(where: { $0.profile.id == profile.id }) else { return }
            entries[index].profile.status = .online
        } else {
            var entry = makeAddedEntry(options, email)
            if let index = entries.firstIndex(where: { $0.profile.id == entry.profile.id }) {
                entry.profile = entries[index].profile
                entry.profile.status = .online
                entries[index] = entry
            } else {
                entries.append(entry)
            }
        }
        activate(options.server)
    }

    private func requireSignIn(_ profile: ServerProfile) {
        guard let index = entries.firstIndex(where: { $0.profile.id == profile.id }) else { return }
        entries[index].profile.status = .authExpired
        failure = Failure(message: "\(profile.name) needs sign-in.", recovery: .signIn(profile))
    }

    private func activate(_ id: ServerProfile.ID?) {
        activeID = id
        contextRevision += 1
        failure = nil
    }
}
