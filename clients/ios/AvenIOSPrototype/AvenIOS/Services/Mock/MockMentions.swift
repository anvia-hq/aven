import Foundation

extension MockFixtures {
    static func mentions(now: Date, sessions: [SessionSummary]) -> [ThreadMention] {
        let examples = [
            (SessionID.landingCopy, "Maya", "Could you review the new headline?", false),
            (SessionID.terminalHighlight, "Sam", "Does this look right in your terminal?", false),
            (SessionID.bunUpgrade, "Maya", "Can you try this on your runner?", false),
            (SessionID.fileTree, "Sam", "The resizing fix is ready to review.", true),
        ]
        return examples.enumerated().compactMap { index, example in
            let (id, author, excerpt, read) = example
            guard let session = sessions.first(where: { $0.id == id }) else { return nil }
            return ThreadMention(
                threadId: id, title: session.title, authorName: author, excerpt: excerpt,
                createdAt: now.addingTimeInterval(-Double(index + 1) * 60), isRead: read)
        }
    }
}
