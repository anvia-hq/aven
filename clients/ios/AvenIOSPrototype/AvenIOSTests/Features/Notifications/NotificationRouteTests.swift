import Foundation
import Testing

@testable import AvenIOS

@MainActor
struct NotificationRouteTests {
    private let route = MockNotificationRoute.thread.route

    @Test func holdsPresentationUntilTheResolverConfirmsTheDestination() async throws {
        let model = NotificationRouteModel()
        let thread = try #require(MockFixtures.sessions(now: .now).first { $0.id == route.threadID })
        let destination = NotificationDestination(profileID: route.profileID, contextRevision: 2, thread: thread)

        await model.receive(route) { resolved in
            #expect(resolved == route)
            #expect(model.state == .resolving)
            return .success(destination)
        }

        #expect(model.state == .destination(destination))
        let router = AppRouter(notificationThread: thread)
        #expect(router.threadsPath == [.detail(thread)])
    }

    @Test func ignoresDuplicateDeliveriesWhileResolvingAndAfterCompletion() async {
        let model = NotificationRouteModel()
        await model.receive(route) { request in
            await model.receive(request) { _ in
                Issue.record("An in-flight duplicate must not be resolved.")
                return .failure(.unavailable)
            }
            return .failure(.denied)
        }
        await model.receive(route) { _ in
            Issue.record("A completed delivery must not be resolved again.")
            return .failure(.unavailable)
        }
        #expect(model.state == .failed(.denied))
    }

    @Test func rejectsADestinationFromTheWrongProfile() async throws {
        let model = NotificationRouteModel()
        let thread = try #require(MockFixtures.sessions(now: .now).first { $0.id == route.threadID })
        await model.receive(route) { _ in
            .success(.init(profileID: MockNotificationRoute.otherProfile.route.profileID, contextRevision: 0, thread: thread))
        }
        #expect(model.state == .failed(.denied))
    }

    @Test func signInAndMissingProfileRecoverToSettings() async {
        for reason in [NotificationRouteFailure.signInRequired, .missingProfile] {
            let model = NotificationRouteModel()
            await model.receive(route) { _ in .failure(reason) }
            #expect(model.state == .failed(reason))
            model.recover()
            #expect(model.state == .idle(.settings))
        }
    }
}
