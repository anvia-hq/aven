import Foundation

public struct SystemNote: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable {
        case process, fork, continued, compaction, notice, drain
    }

    public let kind: Kind
    public let line: String

    public var isHidden: Bool {
        switch kind {
        case .process, .fork, .notice, .drain:
            return true
        case .continued, .compaction:
            return false
        }
    }

    private static let legacyHandOffPrefix = "This is an automatic notice from Aven, not from the person:"
    private static let legacyDrainPrefixes = [
        "This sandbox reached its maximum continuous runtime limit and is stopping.",
        "This workspace reached its cloud sandbox spend limit and the sandbox is stopping.",
        "This sandbox provider is being drained and the sandbox is stopping.",
    ]

    private static let notePattern = try! NSRegularExpression(
        pattern: "^\\[(process|fork|continued|compaction|notice|drain)\\] ([^\\n]+)"
    )

    public static func parse(_ text: String) -> SystemNote? {
        let trimmed = String(text.drop { $0.isWhitespace })
        let nsRange = NSRange(trimmed.startIndex..., in: trimmed)
        if let match = notePattern.firstMatch(in: trimmed, range: nsRange),
           let kindRange = Range(match.range(at: 1), in: trimmed),
           let lineRange = Range(match.range(at: 2), in: trimmed),
           let kind = Kind(rawValue: String(trimmed[kindRange]))
        {
            return SystemNote(
                kind: kind,
                line: String(trimmed[lineRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }

        if trimmed.hasPrefix(legacyHandOffPrefix) {
            return SystemNote(kind: .notice, line: firstLine(trimmed))
        }

        if legacyDrainPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
            return SystemNote(kind: .drain, line: firstLine(trimmed))
        }

        return nil
    }

    private static func firstLine(_ text: String) -> String {
        if let newline = text.firstIndex(of: "\n") {
            return String(text[..<newline]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum UserMessageContent: Equatable, Sendable {
    case hidden
    case continued(String)
    case compaction(String)
    case shipRequest
    case person(driver: String?, text: String)

    private static let shipOpen = "<ship_request>\n"
    private static let shipClose = "\n</ship_request>"
    private static let ownMark = "\u{200B}"

    private static let driverPattern = try! NSRegularExpression(
        pattern: "^\\[driver: ([^\\]\\n]{1,80})\\] ([\\s\\S]*)$"
    )

    public static func parse(_ text: String) -> UserMessageContent {
        if text.hasPrefix(shipOpen) && text.hasSuffix(shipClose) {
            return .shipRequest
        }

        if let note = SystemNote.parse(text) {
            if note.isHidden {
                return .hidden
            }
            switch note.kind {
            case .continued:
                return .continued(note.line)
            case .compaction:
                return .compaction(note.line)
            case .process, .fork, .notice, .drain:
                return .hidden
            }
        }

        let nsRange = NSRange(text.startIndex..., in: text)
        if let match = driverPattern.firstMatch(in: text, range: nsRange),
           let driverRange = Range(match.range(at: 1), in: text),
           let bodyRange = Range(match.range(at: 2), in: text)
        {
            return .person(driver: String(text[driverRange]), text: String(text[bodyRange]))
        }

        let body = text.hasPrefix(ownMark) ? String(text.dropFirst(ownMark.count)) : text
        return .person(driver: nil, text: body)
    }
}

public enum DisplayMessages {
    private static let compactPrompt = "/compact"
    private static let compactedReply = "Compacted."
    private static let nothingToCompactReply = "Nothing to compact."

    public static func prepare(
        _ messages: [Message],
        running: Bool,
        includeReasoning: Bool = true
    ) -> [Message] {
        let folded = foldCompactions(messages, running: running)
        var merged: [Message] = []
        var hiddenBetween = 0

        for (index, message) in folded.enumerated() {
            if isHiddenUserMessage(message) {
                hiddenBetween += 1
                continue
            }

            let live = running && index == folded.count - 1
            if message.role == .assistant,
               hiddenBetween > 0,
               let lastIndex = merged.indices.last,
               merged[lastIndex].role == .assistant,
               !live || hasTrailingTools(merged[lastIndex])
            {
                merged[lastIndex].parts.append(contentsOf: message.parts)
            } else {
                merged.append(message)
            }
            hiddenBetween = 0
        }

        return merged.filter { isVisible($0, includeReasoning: includeReasoning) }
    }

    private static func foldCompactions(_ messages: [Message], running: Bool) -> [Message] {
        var folded: [Message] = []
        let last = messages.count - 1
        var index = 0

        while index < messages.count {
            let message = messages[index]
            if !isCompactRequest(message) {
                folded.append(message)
                index += 1
                continue
            }

            let reply = index + 1 <= last ? messages[index + 1] : nil
            let answer = reply?.role == .assistant
                ? textOf(reply!).trimmingCharacters(in: .whitespacesAndNewlines)
                : ""
            let latest = index == last || (reply != nil && index + 1 == last)

            if answer == nothingToCompactReply {
                folded.append(compactionMessage(id: message.id, line: "Nothing to compact"))
                index += 2
            } else if answer == compactedReply {
                folded.append(compactionMessage(id: message.id, line: "Compacted"))
                index += 2
            } else if let reply, reply.role == .assistant, !reply.parts.isEmpty {
                folded.append(compactionMessage(id: message.id, line: "Compacted"))
                index += 1
            } else if running && latest {
                folded.append(compactionMessage(id: message.id, line: "Compacting…"))
                index += reply?.role == .assistant ? 2 : 1
            } else {
                folded.append(compactionMessage(id: message.id, line: "Compaction did not finish"))
                index += reply?.role == .assistant ? 2 : 1
            }
        }

        return folded
    }

    private static func compactionMessage(id: String, line: String) -> Message {
        Message(id: id, role: .user, parts: [.text("[compaction] \(line)")])
    }

    private static func isCompactRequest(_ message: Message) -> Bool {
        message.role == .user
            && textOf(message).trimmingCharacters(in: .whitespacesAndNewlines) == compactPrompt
    }

    private static func isHiddenUserMessage(_ message: Message) -> Bool {
        guard message.role == .user else { return false }
        return SystemNote.parse(textOf(message))?.isHidden == true
    }

    private static func hasTrailingTools(_ message: Message) -> Bool {
        for part in message.parts.reversed() {
            switch part {
            case .text(let text):
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return false
                }
            case .tool, .reasoning:
                return true
            }
        }
        return false
    }

    private static func isVisible(_ message: Message, includeReasoning: Bool) -> Bool {
        if message.role == .user {
            switch UserMessageContent.parse(textOf(message)) {
            case .hidden:
                return false
            case .continued, .compaction, .shipRequest:
                return true
            case .person(_, let text):
                return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }

        return message.parts.contains { part in
            switch part {
            case .text(let value):
                return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .reasoning(let value):
                return includeReasoning
                    && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .tool:
                return true
            }
        }
    }

    private static func textOf(_ message: Message) -> String {
        message.parts.compactMap { part -> String? in
            if case .text(let value) = part { return value }
            return nil
        }.joined()
    }
}
