enum MockAnnouncementScenario: String, Sendable {
    case none
    case long
    /// Two reads see the same announcement, followed by a replacement.
    case rotating
    case unavailable
}

enum MockAnnouncements {
    static let long = ActivityAnnouncement(
        id: "runner-maintenance",
        title: "Scheduled maintenance for cloud runners this weekend",
        summary: "Some new runs may wait longer to start while cloud runners are updated.",
        body: """
            We’re updating Aven Cloud runners on Saturday from 02:00 to 04:00 UTC.

            Runs that have already started will continue. New runs may stay queued for a few minutes while capacity comes back online.

            Runners on your own machines are unaffected. You can keep reading threads and answering requests in Activity.
            """
    )

    static let replacement = ActivityAnnouncement(
        id: "runner-maintenance-complete",
        title: "Cloud runner maintenance is complete",
        summary: "Cloud runners are accepting new runs again.",
        body: "New runs are starting as usual. Any runs that were queued will start as runners become available."
    )
}
