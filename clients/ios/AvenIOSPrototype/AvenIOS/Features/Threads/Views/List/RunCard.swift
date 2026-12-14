import SwiftUI

/// A running (or not yet started) thread on the board: title, live elapsed timer, project and
/// branch, a one-line summary of finished steps, and the step running right now.
struct RunCard: View {
    let session: SessionSummary
    var showsLiveTimer = true
    var isStale = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .headline) private var avatarColumn: CGFloat = 26

    private var finishedSteps: [AgentStep] { session.recentSteps.filter { !$0.isLive } }
    private var liveStep: AgentStep? { session.recentSteps.last(where: \.isLive) }

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            header

            if session.status == .notStarted {
                Text("Not started yet")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.mutedForeground)
                    .padding(.leading, avatarColumn)
            } else if !isStale, !session.recentSteps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !finishedSteps.isEmpty {
                        Label(ThreadEventReducer.summary(for: finishedSteps), systemImage: "checkmark")
                            .labelStyle(CompactLabelStyle())
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.mutedForeground)
                    }
                    if let liveStep {
                        LiveStepRow(step: liveStep)
                            .id(liveStep.id)
                            .transition(stepTransition)
                    }
                }
                .padding(.leading, avatarColumn)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.35), value: session.recentSteps)
            }
        }
        .padding(AvenSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                .strokeBorder(Color.aven.border, lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
    }

    private var stepTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity)
    }

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: session.status.symbolName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(session.status.tint)
                .frame(width: 16, height: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                let layout =
                    dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.xxs))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: AvenSpacing.xs))
                layout {
                    Text(session.title)
                        .font(Font.aven.panelTitle)
                        .foregroundStyle(Color.aven.foreground)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                        .multilineTextAlignment(.leading)
                        // Inside a List row a Text can be squeezed to one line; keep its full height.
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    trailingStatus
                }
                ThreadRowMeta(session: session, showsBranch: true, showsAge: false)
            }
        }
    }

    @ViewBuilder
    private var trailingStatus: some View {
        if isStale {
            Text("Last known: \(session.status.label)")
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.mutedForeground)
                .fixedSize(horizontal: false, vertical: true)
        } else if showsLiveTimer, session.status == .running, let start = session.runStartedAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(RunFormat.elapsed(from: start, to: context.date))
                    .font(Font.aven.timer)
                    .monospacedDigit()
                    .foregroundStyle(Color.aven.running)
                    .fixedSize()
            }
        } else {
            StatusBadge(status: session.status)
        }
    }
}

/// The step a run is executing now, tinted blue with a progress hairline when known. Shows the
/// safe label only (narration or tool name), never the raw target (PRD §11). At accessibility
/// sizes the label and progress stack instead of truncating.
struct LiveStepRow: View {
    let step: AgentStep
    /// True on the thread screen, where the command or path may be shown.
    var showsTarget = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let layout =
                dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.xxs))
                : AnyLayout(HStackLayout(spacing: AvenSpacing.xs))
            layout {
                HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
                    SpanGlyph(kind: step.kind, isLive: true)
                    Text(step.label)
                        .font(Font.aven.body)
                        .foregroundStyle(Color.aven.foreground)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if !step.detail.isEmpty {
                    Text(step.detail)
                        .font(Font.aven.meta)
                        .monospacedDigit()
                        .foregroundStyle(Color.aven.running)
                        .fixedSize()
                }
            }
            if showsTarget, let target = step.target {
                Text(target)
                    .font(Font.aven.code)
                    .foregroundStyle(Color.aven.mutedForeground)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .truncationMode(.middle)
            }
            if let progress = step.progress {
                MeterBar(value: progress, tint: Color.aven.running, height: 2)
            }
        }
        .padding(.horizontal, AvenSpacing.xs)
        .padding(.vertical, 6)
        .background(Color.aven.runningFill, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 2, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
    }

    private var spokenLabel: String {
        var parts = ["Now: \(step.kind.spokenName), \(step.label)"]
        if showsTarget, let target = step.target { parts.append(target) }
        if !step.detail.isEmpty { parts.append(step.detail) }
        return parts.joined(separator: ", ")
    }
}

/// Redacted stand-in while the first load is in flight.
struct RunCardPlaceholder: View {
    var body: some View {
        RunCard(
            session: SessionSummary(
                id: "placeholder",
                title: "Loading thread title here",
                projectId: "placeholder",
                projectName: "project-name",
                status: .running,
                lastEventSummary: "",
                updatedAt: .now,
                pendingInputCount: 0,
                lastSequence: 0,
                recentSteps: [
                    AgentStep(id: "p1", kind: .tool, label: "loading step label", detail: "0.0s", isLive: false),
                    AgentStep(id: "p2", kind: .tool, label: "loading step label", detail: "0.0s", isLive: true),
                ],
                branch: "aven/00000000",
                runnerName: "runner"
            )
        )
        .redacted(reason: .placeholder)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Run cards") {
    ScrollView {
        VStack(spacing: 10) {
            RunCard(session: PreviewData.running)
            RunCard(session: PreviewData.streaming)
            RunCard(session: PreviewData.notStarted)
            RunCardPlaceholder()
        }
    }
    .previewCard()
}

#Preview("Run card, no narration") {
    var session = PreviewData.running
    session.recentSteps = [
        AgentStep(id: "n1", kind: .tool, label: "read_file", detail: "84ms", isLive: false, target: "src/tools/fetch.ts"),
        AgentStep(id: "n2", kind: .tool, label: "exec_command", detail: "running", isLive: true, target: "pnpm test"),
    ]
    return RunCard(session: session).previewCard()
}

#Preview("Run card, long title, AX3") {
    var session = PreviewData.running
    session.title = "Add a per-host rate limiter to the web fetch tool and cover it with tests"
    return ScrollView { RunCard(session: session) }
        .previewCard()
        .dynamicTypeSize(.accessibility3)
}

#Preview("Live step") {
    LiveStepRow(step: AgentStep(id: "p", kind: .tool, label: "Running the test suite", detail: "12/40", isLive: true, progress: 0.3))
        .previewCard()
}
#endif
