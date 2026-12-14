struct ShipDestination: Equatable, Sendable {
    enum Mode: Hashable, Sendable {
        case open
        case update(Int)
        case openNew

        var title: String {
            switch self {
            case .open: "Open PR"
            case .update(let number): "Update PR #\(number)"
            case .openNew: "Open new PR"
            }
        }
    }

    let repository: String
    let branch: String
    let modes: [Mode]

    init?(session: SessionSummary) {
        guard let branch = session.branch, !branch.isEmpty else { return nil }
        self.repository = session.projectName
        self.branch = branch
        switch session.pullRequest?.state {
        case .open, .draft:
            guard let pull = session.pullRequest else { return nil }
            self.modes = [.update(pull.number), .openNew]
        case .closed, .merged:
            self.modes = [.openNew]
        case nil:
            guard session.pullRequest == nil else { return nil }
            self.modes = [.open]
        }
    }
}

enum ShipSubmission: Equatable {
    case idle
    case submitting
    case accepted
    case rejected(String)
    case unconfirmed
}

enum ShipSubmissionOutcome: Sendable {
    case accepted
    case rejected(String)
    case unconfirmed
}
