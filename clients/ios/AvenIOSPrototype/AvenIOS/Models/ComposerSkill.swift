struct ComposerSkill: Equatable, Sendable {
    enum Source: String, Sendable {
        case repository = "Repository"
        case personal = "Personal"
        case builtIn = "Built-in"
    }

    let name: String
    let summary: String
    let source: Source
}
