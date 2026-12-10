import Foundation

struct WireThreadMention: Decodable, Sendable {
    let threadId: String
    let title: String
    let authorName: String?
    let excerpt: String
    let createdAt: String
    func mention(isRead: Bool) -> ThreadMention {
        ThreadMention(
            threadId: threadId, title: title, authorName: authorName, excerpt: excerpt,
            createdAt: RemoteMapping.date(createdAt), isRead: isRead)
    }
}
