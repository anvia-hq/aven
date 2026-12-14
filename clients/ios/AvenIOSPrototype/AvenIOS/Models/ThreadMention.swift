import Foundation

/// Aven keeps the latest mention per thread for the signed-in person.
struct ThreadMention: Identifiable, Sendable {
    var id: String { threadId }

    let threadId: String
    let title: String
    let authorName: String?
    let excerpt: String
    let createdAt: Date?
    var isRead: Bool
}

struct MentionsInbox: Sendable {
    /// The server lists up to 30 recent mentions.
    var mentions: [ThreadMention]
    /// The complete set of unread thread IDs, including those outside the recent list.
    var unreadThreadIDs: Set<String>

    mutating func markRead(threadId: String?) {
        if let threadId {
            unreadThreadIDs.remove(threadId)
        } else {
            unreadThreadIDs.removeAll()
        }
        for index in mentions.indices where threadId == nil || mentions[index].threadId == threadId {
            mentions[index].isRead = true
        }
    }
}
