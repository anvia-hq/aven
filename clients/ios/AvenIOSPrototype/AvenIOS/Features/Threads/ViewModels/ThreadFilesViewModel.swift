import Foundation
import Observation

struct ThreadFolder: Hashable {
    let path: String
    let name: String

    static let root = Self(path: "", name: "Files")

    func child(named name: String) -> Self {
        Self(path: entryPath(name), name: name)
    }

    func file(named name: String) -> ThreadFileRoute {
        ThreadFileRoute(path: entryPath(name), name: name)
    }

    private func entryPath(_ name: String) -> String {
        path.isEmpty ? name : "\(path)/\(name)"
    }
}

struct ThreadFileRoute: Hashable {
    let path: String
    let name: String
}

@MainActor
@Observable
final class ThreadFilesViewModel {
    enum ViewState: Equatable {
        case loading
        case loaded([ThreadFileEntry])
        case runnerUnavailable
        case failure(AvenError)
    }

    let folder: ThreadFolder
    private(set) var state: ViewState = .loading
    private(set) var attempt = 0
    private let sessionID: String
    private let service: any AvenService

    init(folder: ThreadFolder, sessionID: String, service: any AvenService) {
        self.folder = folder
        self.sessionID = sessionID
        self.service = service
    }

    func load() async {
        guard state == .loading else { return }
        let request = attempt
        let next: ViewState
        do {
            switch try await service.threadFiles(sessionId: sessionID, path: folder.path) {
            case .available(let entries):
                next = .loaded(entries.sorted(by: Self.comesBefore))
            case .runnerUnavailable:
                next = .runnerUnavailable
            }
        } catch is CancellationError {
            return
        } catch {
            next = .failure(error as? AvenError ?? .unknown)
        }
        guard request == attempt, !Task.isCancelled else { return }
        state = next
    }

    func retry() {
        state = .loading
        attempt += 1
    }

    nonisolated private static func comesBefore(_ lhs: ThreadFileEntry, _ rhs: ThreadFileEntry) -> Bool {
        if lhs.kind != rhs.kind { return lhs.kind == .directory }
        let comparison = lhs.name.localizedStandardCompare(rhs.name)
        return comparison == .orderedSame ? lhs.name < rhs.name : comparison == .orderedAscending
    }
}

@MainActor
@Observable
final class ThreadFileViewerModel {
    enum ViewState: Equatable {
        case loading
        case text(lines: [String], truncated: Bool)
        case binary
        case missing
        case runnerUnavailable
        case failure(AvenError)
    }

    let file: ThreadFileRoute
    private(set) var state: ViewState = .loading
    private(set) var attempt = 0
    private let sessionID: String
    private let service: any AvenService

    init(file: ThreadFileRoute, sessionID: String, service: any AvenService) {
        self.file = file
        self.sessionID = sessionID
        self.service = service
    }

    func load() async {
        let request = attempt
        let next: ViewState
        do {
            switch try await service.threadFile(sessionId: sessionID, path: file.path) {
            case .text(let text, let truncated):
                let lines = text.isEmpty ? [] : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
                next = .text(lines: lines, truncated: truncated)
            case .binary: next = .binary
            case .missing: next = .missing
            case .runnerUnavailable: next = .runnerUnavailable
            }
        } catch is CancellationError {
            return
        } catch {
            next = .failure(error as? AvenError ?? .unknown)
        }
        guard request == attempt, !Task.isCancelled else { return }
        state = next
    }

    /// Discard text and invalidate any read still in flight when the viewer closes or retries.
    func clear() {
        attempt += 1
        state = .loading
    }
}
