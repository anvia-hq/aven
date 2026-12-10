import Testing

@testable import AvenIOS

@Suite("Ship submission")
struct ShipSubmissionTests {
    @Test func choosesModesForTheExistingPullRequestState() throws {
        let sessions = MockFixtures.sessions(now: .now)
        let new = try #require(sessions.first { $0.id == MockFixtures.SessionID.webFetch })
        let merged = try #require(sessions.first { $0.id == MockFixtures.SessionID.landingCopy })
        let draft = try #require(sessions.first { $0.id == MockFixtures.SessionID.webFetchRetry })
        #expect(ShipDestination(session: new)?.modes == [.open])
        #expect(ShipDestination(session: merged)?.modes == [.openNew])
        #expect(ShipDestination(session: draft)?.modes == [.update(32), .openNew])
    }

    @Test func ambiguousResponseStillBlocksADuplicateWhenTheMockReceivedIt() async throws {
        let service = MockAvenService(scenario: .happy, latency: .zero, shipFixture: .ambiguousOnce)
        let id = MockFixtures.SessionID.landingCopy
        let session = try await service.reachableSession(id)
        let destination = try #require(ShipDestination(session: session))
        let outcome = try await service.requestShip(sessionId: id, destination: destination, mode: .openNew)
        guard case .unconfirmed = outcome else {
            Issue.record("Expected no confirmation from the mock")
            return
        }

        #expect(try await service.shipReadiness(sessionId: id) == .busy(MockShip.inProgress))
        let duplicate = try await service.requestShip(sessionId: id, destination: destination, mode: .openNew)
        guard case .rejected = duplicate else {
            Issue.record("Expected the duplicate to be rejected")
            return
        }
        #expect(await service.acceptedShipModes[id] == .openNew)
    }
}
