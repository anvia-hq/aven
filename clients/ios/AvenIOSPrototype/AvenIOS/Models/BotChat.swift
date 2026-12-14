import Foundation

struct ChatBot: Sendable {
    let id: String
    let name: String
    let avatar: String
    let isMain: Bool

    var initials: String {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    /// Native support for the circle family of Aven’s avatar settings.
    var circleColor: UInt32? {
        guard let settings = try? JSONDecoder().decode(AvatarSetting.self, from: Data(avatar.utf8)),
            settings.family == "circle", settings.accessory == nil || settings.accessory == "none",
            settings.color.hasPrefix("#"), settings.color.utf8.count == 7,
            settings.color.dropFirst().allSatisfy(\.isHexDigit)
        else { return nil }
        return UInt32(settings.color.dropFirst(), radix: 16)
    }

    private struct AvatarSetting: Decodable {
        let family: String
        let color: String
        let accessory: String?
    }
}

struct BotChatMessage: Identifiable, Sendable {
    enum Role: Sendable { case bot, user }
    let id: String
    let role: Role
    let text: String
    var questions: [BotReplyQuestion] = []
}

struct BotReplyQuestion: Identifiable, Sendable {
    struct Choice: Identifiable, Sendable {
        let label: String
        let value: String
        var id: String { value }
    }

    let id: String
    let text: String
    let choices: [Choice]
}

enum BotChatEvent: Sendable {
    case snapshot([BotChatMessage], typing: Bool)
    case message(BotChatMessage)
    case typing(Bool)
    case reconnecting
}

enum BotAttentionReason: String, CaseIterable, Sendable {
    case question, goal, schedule, message

    var label: String {
        switch self {
        case .question: "Needs your answer"
        case .goal: "Goal blocked"
        case .schedule: "Schedule failed"
        case .message: "New message"
        }
    }

    var symbolName: String {
        switch self {
        case .question: "questionmark.bubble"
        case .goal: "flag"
        case .schedule: "clock.badge.exclamationmark"
        case .message: "envelope.badge"
        }
    }

    var requiresWeb: Bool { self == .goal || self == .schedule }
}

enum BotChatLimits {
    static let messageLength = 4_000
}

protocol BotChatService: Sendable {
    func mainBot() async throws -> ChatBot
    func attention() async throws -> BotAttentionReason?
    func markRead(botID: String) async throws
    func events(for botID: String) async -> AsyncThrowingStream<BotChatEvent, Error>
    func sendMessage(_ text: String, to botID: String) async throws
}
