import Foundation

public struct MemoryFolderTarget: Equatable, Hashable, Sendable {
    public var scope: MemoryScope
    public var projectId: String?
    public var botId: String?

    public init(scope: MemoryScope, projectId: String? = nil, botId: String? = nil) {
        self.scope = scope
        self.projectId = projectId
        self.botId = botId
    }
}

public struct MemoryFolderSection: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { key }
    public var key: String
    public var label: String
    public var description: String
    public var folder: MemoryFolderTarget
    public var notes: [MemoryNote]

    public init(
        key: String,
        label: String,
        description: String,
        folder: MemoryFolderTarget,
        notes: [MemoryNote] = []
    ) {
        self.key = key
        self.label = label
        self.description = description
        self.folder = folder
        self.notes = notes
    }
}

public enum MemoryCatalog {
    public static let noteMaxLength = 8000
    public static let defaultNoteBody = "---\ndescription: \ntype: user\n---\n"
    public static let noteNameRule =
        "Lowercase letters, digits, '.', '_' and '-', ending in .md (at most 80 characters)"

    public static func isValidNoteName(_ name: String) -> Bool {
        let pattern = #"^[a-z0-9][a-z0-9._-]{0,78}\.md\z"#
        return name.range(of: pattern, options: .regularExpression) != nil
    }

    public static func projectPlace(_ project: Project) -> String {
        project.repoFullName ?? project.directory ?? ""
    }

    public static func key(scope: MemoryScope, projectId: String?, botId: String?) -> String {
        switch scope {
        case .personal:
            return "personal"
        case .project:
            return "project:\(projectId ?? "")"
        case .bot:
            return "bot:\(botId ?? "")"
        }
    }

    public static func sections(
        notes: [MemoryNote],
        projects: [Project],
        bots: [Bot]
    ) -> [MemoryFolderSection] {
        var order: [String] = []
        var byKey: [String: MemoryFolderSection] = [:]

        func insert(_ section: MemoryFolderSection) {
            if byKey[section.key] == nil {
                order.append(section.key)
            }
            byKey[section.key] = section
        }

        insert(
            MemoryFolderSection(
                key: "personal",
                label: "You",
                description: "About you, for every project and every bot.",
                folder: MemoryFolderTarget(scope: .personal)
            )
        )

        for project in projects {
            let key = "project:\(project.id)"
            insert(
                MemoryFolderSection(
                    key: key,
                    label: project.name,
                    description: "Your work in \(projectPlace(project)), for its threads.",
                    folder: MemoryFolderTarget(scope: .project, projectId: project.id)
                )
            )
        }

        for bot in bots {
            let key = "bot:\(bot.id)"
            insert(
                MemoryFolderSection(
                    key: key,
                    label: bot.name,
                    description: "What \(bot.name) keeps for itself.",
                    folder: MemoryFolderTarget(scope: .bot, botId: bot.id)
                )
            )
        }

        for note in notes {
            let key = key(scope: note.scope, projectId: note.projectId, botId: note.botId)
            if byKey[key] == nil, note.scope == .project, let projectId = note.projectId {
                insert(
                    MemoryFolderSection(
                        key: key,
                        label: "A project of another workspace",
                        description: "Switch to its workspace to see which.",
                        folder: MemoryFolderTarget(scope: .project, projectId: projectId)
                    )
                )
            }
            byKey[key]?.notes.append(note)
        }

        return order.compactMap { byKey[$0] }
    }

    public static func folderLabel(for event: MemoryEvent, in sections: [MemoryFolderSection]) -> String {
        let key = key(scope: event.scope, projectId: event.projectId, botId: event.botId)
        return sections.first { $0.key == key }?.label ?? "A folder that is gone"
    }
}
