import SwiftUI

/// One thread that is not running or waiting (PRD F-12): status, title, then the shared metadata
/// line (project, pull request, runner, age). A failed run adds its error on one line. Forks sit
/// indented under their parent with a branch mark.
struct ThreadRow: View {
    let session: SessionSummary
    let isNested: Bool
    let now: Date
    var showsNew = false
    var showsProject = true
    var isStale = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var indent: CGFloat = 22
    @ScaledMetric(relativeTo: .footnote) private var iconColumn: CGFloat = 16

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: session.status.symbolName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isStale ? Color.aven.mutedForeground : session.status.tint)
                .frame(width: iconColumn)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if session.parentSessionId != nil {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.aven.mutedForeground)
                    }
                    Text(session.title)
                        .font(Font.aven.body)
                        .foregroundStyle(Color.aven.foregroundSoft)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if session.isShelved {
                        Label(session.state.label, systemImage: session.state.symbolName)
                            .labelStyle(CompactLabelStyle())
                            .font(Font.aven.pill)
                            .foregroundStyle(Color.aven.mutedForeground)
                            .fixedSize()
                    }
                    if showsNew {
                        HStack(spacing: AvenSpacing.xs) {
                            StatusDot(kind: .finished)
                            Text("New")
                                .font(Font.aven.pill)
                                .foregroundStyle(Color.aven.info)
                        }
                        .fixedSize()
                        .accessibilityHidden(true)
                    }
                }
                if session.status == .failed, !session.lastEventSummary.isEmpty {
                    Text(session.lastEventSummary)
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.failed)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 1)
                }
                if isStale {
                    Text("Last known: \(session.status.label)")
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
                ThreadRowMeta(session: session, now: now, showsProject: showsProject)
            }
        }
        .padding(.vertical, AvenSpacing.xs)
        .padding(.leading, isNested ? indent : 0)
        .frame(minHeight: AvenSpacing.minTapTarget)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.aven.border).frame(height: 1)
        }
        .contentShape(Rectangle())
    }
}

#if DEBUG
#Preview("Thread rows") {
    VStack(spacing: 0) {
        ThreadRow(session: PreviewData.idle, isNested: false, now: PreviewData.now, showsNew: true)
        ThreadRow(session: PreviewData.failed, isNested: false, now: PreviewData.now)
        ThreadRow(session: PreviewData.fork, isNested: true, now: PreviewData.now)
        ThreadRow(session: PreviewData.notStarted, isNested: false, now: PreviewData.now)
    }
    .previewCard()
}

#Preview("Snoozed and archived rows") {
    VStack(spacing: 0) {
        ThreadRow(session: PreviewData.session(MockFixtures.SessionID.bunUpgrade), isNested: false, now: PreviewData.now)
        ThreadRow(session: PreviewData.session(MockFixtures.SessionID.onboardingCopy), isNested: false, now: PreviewData.now)
    }
    .previewCard()
}

#Preview("Thread rows, AX3") {
    ScrollView {
        VStack(spacing: 0) {
            ThreadRow(session: PreviewData.idle, isNested: false, now: PreviewData.now, showsNew: true)
            ThreadRow(session: PreviewData.failed, isNested: false, now: PreviewData.now)
            ThreadRow(session: PreviewData.fork, isNested: true, now: PreviewData.now)
        }
    }
    .previewCard()
    .dynamicTypeSize(.accessibility3)
}
#endif
