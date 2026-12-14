import Foundation

struct ComposerSuggestionState {
    enum Kind: Character, Sendable {
        case file = "@"
        case skill = "/"
    }

    struct Query: Equatable, Sendable {
        let kind: Kind
        let text: String
    }

    struct Trigger: Equatable, Sendable {
        let query: Query
        let replacement: NSRange

        func inserting(_ token: String, into text: String, continuesQuery: Bool = false) -> (text: String, cursor: NSRange)? {
            guard let range = Range(replacement, in: text) else { return nil }
            let suffix = text[range.upperBound...]
            let separator = continuesQuery || suffix.first?.isWhitespace == true ? "" : " "
            let inserted = token + separator
            let offset =
                replacement.location + inserted.utf16.count + (!continuesQuery && separator.isEmpty ? suffix.prefix(1).utf16.count : 0)
            return (text.replacingCharacters(in: range, with: inserted), NSRange(location: offset, length: 0))
        }
    }

    static func trigger(in text: String, selection: NSRange) -> Trigger? {
        guard selection.length == 0, selection.location != NSNotFound, let caret = Range(selection, in: text)?.lowerBound else {
            return nil
        }
        let prefix = text[..<caret]
        let word = prefix.reversed().prefix { !$0.isWhitespace }.reversed()
        guard let symbol = word.first, let kind = Kind(rawValue: symbol), !word.dropFirst().contains(symbol) else { return nil }
        let start = text.index(caret, offsetBy: -word.count)
        let suffix = text[caret...].prefix { !$0.isWhitespace }
        let replacement = NSRange(start..<suffix.endIndex, in: text)
        return Trigger(query: Query(kind: kind, text: String(word.dropFirst())), replacement: replacement)
    }
}
