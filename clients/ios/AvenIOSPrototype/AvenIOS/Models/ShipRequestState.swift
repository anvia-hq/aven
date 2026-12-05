enum ShipRequestState: Sendable, Hashable {
    case accepted
    case running
    case failed(String)
    case awaitingResult
    case confirmed(PullRequestRef)

    static func hidesPrompt(_ text: String) -> Bool {
        text.hasPrefix("<ship_request>\n") && text.hasSuffix("\n</ship_request>")
    }
}
