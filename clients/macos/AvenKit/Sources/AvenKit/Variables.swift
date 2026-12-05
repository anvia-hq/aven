import Foundation

public struct Variable: Codable, Equatable, Sendable, Identifiable {
    public var name: String
    public var secret: Bool
    public var value: String?
    public var valueHint: String?
    public var updatedAt: String

    public var id: String { name }

    public var shown: String {
        secret ? "••••••\(valueHint ?? "")" : (value ?? "")
    }

    public init(name: String, secret: Bool, value: String?, valueHint: String?, updatedAt: String) {
        self.name = name
        self.secret = secret
        self.value = value
        self.valueHint = valueHint
        self.updatedAt = updatedAt
    }
}

public struct VariableEvent: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var action: String
    public var secret: Bool
    public var source: String
    public var createdAt: String
    public var actor: String?
}

public struct ParsedEntry: Equatable, Sendable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public struct EnvIssue: Equatable, Sendable {
    public var line: Int
    public var text: String
    public var reason: String
}

public enum VariableRules {
    public static let maxNameLength = 128
    public static let maxValueLength = 8192
    public static let maxVariables = 100
    public static let minRedactedLength = 8

    private static let name = try! NSRegularExpression(pattern: "^[A-Za-z_][A-Za-z0-9_]*$")
    private static let reserved = try! NSRegularExpression(
        pattern: "^(PATH|HOME|USER|SHELL|PWD|LD_.*|AVEN_.*|GH_.*|GITHUB_.*|GIT_.*)$",
        options: [.caseInsensitive])
    private static let line = try! NSRegularExpression(
        pattern: "^(?:export\\s+)?([A-Za-z_][A-Za-z0-9_]*)\\s*=\\s*([\\s\\S]*)$")

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    public static func isValidName(_ text: String) -> Bool { matches(name, text) }
    public static func isReserved(_ text: String) -> Bool { matches(reserved, text) }

    public enum Problem: Equatable, Sendable {
        case name, reserved, duplicate, long

        public var text: String {
            switch self {
            case .name: "Use letters, digits and underscores, not starting with a digit"
            case .reserved: "Reserved for Aven's own use, so it cannot be saved. Rename or remove it."
            case .duplicate: "Named twice"
            case .long: "The value is too long"
            }
        }
    }

    public static func problem(name raw: String, value: String, others: [String]) -> Problem? {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        if trimmed.count > maxNameLength || !isValidName(trimmed) { return .name }
        if isReserved(trimmed) { return .reserved }
        if others.contains(where: { $0.trimmingCharacters(in: .whitespaces) == trimmed }) { return .duplicate }
        if value.count > maxValueLength { return .long }
        return nil
    }

    public static func looksLikeEnv(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("\n") { return !parseEnv(text).entries.isEmpty }
        return matches(line, trimmed)
    }

    private static func unquote(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let quote = text.first, quote == "\"" || quote == "'" {
            var index = text.index(after: text.startIndex)
            var inner = ""
            var closed = false
            while index < text.endIndex {
                let char = text[index]
                if quote == "\"", char == "\\", text.index(after: index) < text.endIndex {
                    let next = text[text.index(after: index)]
                    switch next {
                    case "n": inner.append("\n")
                    case "r": inner.append("\r")
                    case "t": inner.append("\t")
                    default: inner.append(next)
                    }
                    index = text.index(index, offsetBy: 2)
                    continue
                }
                if char == quote {
                    closed = true
                    index = text.index(after: index)
                    break
                }
                inner.append(char)
                index = text.index(after: index)
            }
            let rest = text[index...].trimmingCharacters(in: .whitespaces)
            if closed, rest.isEmpty || rest.hasPrefix("#") { return inner }
        }
        if let range = text.range(of: #"\s#"#, options: .regularExpression) {
            return String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func captures(_ text: String) -> (name: String, value: String)? {
        guard let match = line.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let nameRange = Range(match.range(at: 1), in: text),
            let valueRange = Range(match.range(at: 2), in: text)
        else { return nil }
        return (String(text[nameRange]), String(text[valueRange]))
    }

    private static func quoteIsClosed(_ value: String) -> Bool {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let quote = text.first else { return true }
        var escaped = false
        for char in text.dropFirst() {
            if escaped { escaped = false; continue }
            if char == "\\" { escaped = true; continue }
            if char == quote { return true }
        }
        return false
    }

    public static func parseEnv(_ source: String) -> (entries: [ParsedEntry], issues: [EnvIssue]) {
        var order: [String] = []
        var values: [String: String] = [:]
        var issues: [EnvIssue] = []
        let cleaned = source.hasPrefix("\u{FEFF}") ? String(source.dropFirst()) : source
        let lines = cleaned.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            var text = lines[index].trimmingCharacters(in: .whitespaces)
            let number = index + 1
            index += 1
            if text.isEmpty || text.hasPrefix("#") { continue }
            if let opening = captures(text),
                let first = opening.value.trimmingCharacters(in: .whitespaces).first,
                first == "\"" || first == "'"
            {
                while let current = captures(text), !quoteIsClosed(current.value), index < lines.count {
                    text += "\n" + lines[index]
                    index += 1
                }
            }
            guard let match = captures(text) else {
                issues.append(EnvIssue(line: number, text: String(text.prefix(60)), reason: "Not NAME=value"))
                continue
            }
            let value = unquote(match.value)
            if match.name.count > maxNameLength {
                issues.append(EnvIssue(line: number, text: String(match.name.prefix(40)), reason: "Name is too long"))
            } else if value.count > maxValueLength {
                issues.append(EnvIssue(line: number, text: match.name, reason: "Value is too long"))
            } else {
                order.removeAll { $0 == match.name }
                order.append(match.name)
                values[match.name] = value
            }
        }
        var entries = order.map { ParsedEntry(name: $0, value: values[$0] ?? "") }
        if entries.count > maxVariables {
            issues.append(EnvIssue(line: 0, text: "", reason: "Only the first \(maxVariables) variables are added"))
            entries = Array(entries.prefix(maxVariables))
        }
        return (entries, issues)
    }
}
