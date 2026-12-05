import Foundation

extension RemoteAvenService {
    nonisolated func events() -> AsyncStream<AgentEvent> {
        AsyncStream { continuation in
            let task = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: pollInterval)
                    guard !Task.isCancelled else { break }
                    do {
                        let updates = try await self.poll()
                        continuation.yield(Self.listConnection(.live))
                        for event in updates { continuation.yield(event) }
                    } catch let error as AvenError where error == .signedOut || error == .sessionExpired {
                        break
                    } catch let error as AvenError where error == .serverUnreachable || error == .hostUnreachable {
                        continuation.yield(Self.listConnection(.reconnecting))
                    } catch {
                        // Keep the last list and retry on the next poll.
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// A list-wide signal, with no thread or sequence, for the read-only UI.
    private static func listConnection(_ connection: StreamConnection) -> AgentEvent {
        AgentEvent(
            eventId: UUID().uuidString, sequence: 0, sessionId: "", timestamp: .now, kind: .connectionChanged(connection))
    }
}
