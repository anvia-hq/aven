import SwiftUI

/// The metadata line every thread in the list shares (PRD F-12): project, branch (optional),
/// pull request with its state, runner, and age. Wraps onto several lines at accessibility
/// sizes instead of truncating. VoiceOver reads it through `ThreadSpokenSummary`, so it is
/// hidden from accessibility here.
struct ThreadRowMeta: View {
    let session: SessionSummary
    var showsBranch = false
    var showsAge = true
    var now: Date = .now
    /// `mutedOnTint` on the amber banner, where the usual muted grey is too faint.
    var tone: Color = Color.aven.mutedForeground
    var showsProject = true

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.xxs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 6))

        layout {
            if showsProject {
                Text(session.projectName)
                    .font(Font.aven.meta)
                    .foregroundStyle(tone)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .layoutPriority(1)
            }
            if showsBranch, let branch = session.branch {
                CodeChip(text: branch, systemImage: "arrow.triangle.branch")
            }
            if let pullRequest = session.pullRequest {
                CodeChip(
                    text: "#\(pullRequest.number)" + (pullRequest.state.map { " \($0.label)" } ?? ""),
                    systemImage: pullRequest.state?.symbolName ?? "arrow.triangle.pull"
                )
            }
            if let runner = session.runnerName {
                Label(runner, systemImage: "desktopcomputer")
                    .labelStyle(CompactLabelStyle())
                    .font(Font.aven.meta)
                    .foregroundStyle(tone)
                    .lineLimit(1)
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            if showsAge {
                Text(RunFormat.age(of: session.updatedAt, now: now))
                    .font(Font.aven.meta)
                    .monospacedDigit()
                    .foregroundStyle(tone)
                    .fixedSize()
            }
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Metadata") {
    VStack(alignment: .leading, spacing: AvenSpacing.sm) {
        ThreadRowMeta(session: PreviewData.idle, now: PreviewData.now)
        ThreadRowMeta(session: PreviewData.running, showsBranch: true, showsAge: false, now: PreviewData.now)
        ThreadRowMeta(session: PreviewData.waitingOnSecret, now: PreviewData.now)
    }
    .previewCard()
}

#Preview("Metadata, AX3") {
    ThreadRowMeta(session: PreviewData.idle, now: PreviewData.now)
        .previewCard()
        .dynamicTypeSize(.accessibility3)
}
#endif
