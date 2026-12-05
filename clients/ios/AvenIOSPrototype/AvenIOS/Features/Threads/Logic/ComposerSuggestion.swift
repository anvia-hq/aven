import Foundation

enum ComposerSuggestionResults {
    case available([ComposerSuggestion])
    case unavailable
}

enum ComposerSuggestion: Equatable, Identifiable {
    case file(ThreadFileEntry)
    case skill(ComposerSkill)

    var id: String {
        switch self {
        case .file(let file): "fileSuggestion.\(file.name)"
        case .skill(let skill): "skillSuggestion.\(skill.name)"
        }
    }

    var continuesQuery: Bool {
        if case .file(let file) = self { return file.kind == .directory }
        return false
    }

    var token: String {
        switch self {
        case .file(let file): "@\(file.name)\(continuesQuery ? "/" : "")"
        case .skill(let skill): "/\(skill.name)"
        }
    }

    static func matchingSkills(_ catalog: [ComposerSkill], query: String) -> [ComposerSkill] {
        var seen = Set<String>()
        return catalog.filter { skill in
            seen.insert(skill.name).inserted && (query.isEmpty || skill.name.localizedCaseInsensitiveContains(query))
        }
    }
}
