import Foundation

extension MockFixtures {
    static let personalWorkspace = Organization(id: "org-personal", name: "Personal")
    static let studioWorkspace = Organization(id: "org-studio", name: "Studio")

    static let studioProject = ProjectRef(id: "p-studio", name: "studio-web", runnerId: "r-studio")
    static let studioRunner = Runner(id: "r-studio", name: "Studio Mac", isOnline: true)

    static func studioSessions(now: Date) -> [SessionSummary] {
        [
            SessionSummary(
                id: "s-studio-release", title: "Review the release notes", projectId: studioProject.id, projectName: studioProject.name,
                status: .idle, lastEventSummary: "Draft ready for review", updatedAt: now.addingTimeInterval(-60),
                pendingInputCount: 0, lastSequence: 1, runnerName: studioRunner.name
            ),
            SessionSummary(
                id: "s-studio-onboarding", title: "Update onboarding checklist", projectId: studioProject.id,
                projectName: studioProject.name,
                status: .idle, lastEventSummary: "Updated 3 steps", updatedAt: now.addingTimeInterval(-10 * 60),
                pendingInputCount: 0, lastSequence: 1, runnerName: studioRunner.name
            ),
        ]
    }
}
