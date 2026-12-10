import SwiftUI

/// One thread entry: the person's messages as grey bubbles on the right, agent prose as plain
/// text, tool activity collapsed, questions as cards.
struct ThreadItemView: View {
    let item: ThreadItem
    let isAnswered: Bool
    var refreshShip: () -> Void = {}
    var openShipChecks: (PullRequestRef) -> Void = { _ in }

    var body: some View {
        switch item.kind {
        case .userMessage(let text) where ShipRequestState.hidesPrompt(text):
            ShipRequestCard(state: .awaitingResult, refresh: refreshShip, openChecks: openShipChecks)
        case .userMessage(let text):
            UserBubble(text: text, photos: item.photos)
        case .agentMessage(let markdown):
            AgentMessageView(markdown: markdown)
        case .activity(let summary, let steps):
            ActivityGroupRow(summary: summary, steps: steps)
        case .question(let text):
            QuestionCard(question: text, isAnswered: isAnswered)
        case .meta(let text):
            MetaLine(text: text, timestamp: item.timestamp)
        case .failure(let message):
            RunFailureCard(message: message)
        case .artifacts(let artifacts):
            ArtifactGrid(artifacts: artifacts)
        case .shipRequest(let state):
            ShipRequestCard(state: state, refresh: refreshShip, openChecks: openShipChecks)
        }
    }
}

struct UserBubble: View {
    let text: String
    var photos: [ThreadPhotoReference] = []

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                if !text.isEmpty { Text(text).font(Font.aven.message).textSelection(.enabled) }
                ForEach(photos) { photo in
                    Label(photo.name, systemImage: "photo")
                        .font(Font.aven.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Color.aven.foreground)
            .padding(.horizontal, AvenSpacing.sm)
            .padding(.vertical, 10)
            .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.bubbleRadius, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(accessibilityMessage)")
        .accessibilityIdentifier(ifPresent: photos.isEmpty ? nil : "userPhotoMessage")
    }

    private var accessibilityMessage: String {
        guard !photos.isEmpty else { return text }
        let photoNames = photos.map(\.name).joined(separator: ", ")
        return text.isEmpty ? "Photos: \(photoNames)" : "\(text). Photos: \(photoNames)"
    }
}

struct AgentMessageView: View {
    let markdown: String

    var body: some View {
        Text(Self.render(markdown))
            .font(Font.aven.message)
            .foregroundStyle(Color.aven.foreground)
            .lineSpacing(3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    /// Inline Markdown with code spans drawn as mono chips.
    static func render(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var text = try? AttributedString(markdown: markdown, options: options) else {
            return AttributedString(markdown)
        }
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true {
            text[run.range].font = Font.aven.code
            text[run.range].backgroundColor = Color.aven.raised
            text[run.range].foregroundColor = Color.aven.foregroundSoft
        }
        return text
    }
}

/// "Ran 3 commands ›": collapsed by default, expands to the individual steps.
/// A live step stays visible under the summary while it runs.
struct ActivityGroupRow: View {
    let summary: String
    let steps: [AgentStep]

    @State private var isExpanded: Bool

    init(summary: String, steps: [AgentStep], isExpanded: Bool = false) {
        self.summary = summary
        self.steps = steps
        _isExpanded = State(initialValue: isExpanded)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var liveStep: AgentStep? { steps.last(where: \.isLive) }
    private var finished: [AgentStep] { steps.filter { !$0.isLive } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !finished.isEmpty {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { isExpanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        Text(ThreadEventReducer.summary(for: finished))
                            .font(Font.aven.caption)
                    }
                    .foregroundStyle(Color.aven.mutedForeground)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ThreadEventReducer.summary(for: finished))
                .accessibilityHint(isExpanded ? "Hides the steps" : "Shows the steps")

                if isExpanded {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(finished) { step in
                            StepLine(step: step)
                        }
                    }
                    .padding(.leading, 14)
                    .transition(.opacity)
                }
            }
            if let liveStep {
                LiveStepRow(step: liveStep, showsTarget: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One step inside a thread's transcript: the label, then what the tool acted on. The target
/// (command, path) belongs here, on the thread screen; the list never shows it (PRD §11).
private struct StepLine: View {
    let step: AgentStep

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var labelText: Text {
        Text(step.label).font(Font.aven.caption).foregroundStyle(Color.aven.foregroundSoft)
    }

    private var targetText: Text {
        Text(step.target.map { "  \($0)" } ?? "").font(Font.aven.code).foregroundStyle(Color.aven.mutedForeground)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
            SpanGlyph(kind: step.kind)
            Text("\(labelText)\(targetText)")
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if step.detail == "failed" {
                Label("failed", systemImage: "xmark")
                    .labelStyle(CompactLabelStyle())
                    .font(Font.aven.meta)
                    .foregroundStyle(Color.aven.failed)
            } else {
                Text(step.detail)
                    .font(Font.aven.meta)
                    .monospacedDigit()
                    .foregroundStyle(Color.aven.mutedForeground)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [step.kind.spokenName + ": " + step.label, step.target, step.detail.isEmpty ? nil : step.detail]
                .compactMap(\.self).joined(separator: ", "))
    }
}

struct QuestionCard: View {
    let question: String
    let isAnswered: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(
                isAnswered ? "The agent asked" : "The agent is waiting for you",
                systemImage: isAnswered ? "checkmark.bubble" : "questionmark.bubble"
            )
            .labelStyle(CompactLabelStyle())
            .font(Font.aven.pill)
            .foregroundStyle(isAnswered ? Color.aven.mutedForeground : Color.aven.needsYou)
            Text(question)
                .font(Font.aven.message)
                .foregroundStyle(Color.aven.foreground)
        }
        .padding(AvenSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isAnswered ? Color.aven.card : Color.aven.needsYouFill,
            in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                .strokeBorder(isAnswered ? Color.aven.border : Color.aven.needsYouLine, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("questionCard")
    }
}

/// The run failed: the server's message, marked by icon and words, not colour alone.
struct RunFailureCard: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
            Label {
                Text("Run failed").font(Font.aven.panelTitle).foregroundStyle(Color.aven.foreground)
            } icon: {
                Image(systemName: "xmark.octagon").foregroundStyle(Color.aven.failed)
            }
            Text(message)
                .font(Font.aven.body)
                .foregroundStyle(Color.aven.foregroundSoft)
                .textSelection(.enabled)
        }
        .padding(AvenSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.aven.failedFill, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                .strokeBorder(Color.aven.failedLine, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("runFailure")
    }
}

/// Shown under the transcript while the agent works: a spinner (a still icon with Reduce
/// Motion), "Working…" and the run's elapsed time.
struct WorkingIndicator: View {
    let startedAt: Date?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: AvenSpacing.xs) {
                if reduceMotion {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(Color.aven.running)
                } else {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.aven.running)
                }
                Text("Working…")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.foregroundSoft)
                if let startedAt {
                    Text(RunFormat.elapsed(from: startedAt, to: context.date))
                        .font(Font.aven.meta)
                        .monospacedDigit()
                        .foregroundStyle(Color.aven.mutedForeground)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                startedAt.map { "Working, for \(RunFormat.spokenElapsed(from: $0, to: context.date))" } ?? "Working")
        }
        .accessibilityIdentifier("workingIndicator")
    }
}

/// Aven Cloud is preparing the run's sandbox, or has just finished.
struct SandboxPreparationRow: View {
    let phase: SandboxPhase

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: AvenSpacing.xs) {
            if phase == .preparing, !reduceMotion {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "shippingbox")
                    .foregroundStyle(Color.aven.mutedForeground)
            }
            Text(phase == .preparing ? "Preparing sandbox" : "Sandbox ready")
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.mutedForeground)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sandboxPreparation")
    }
}

struct MetaLine: View {
    let text: String
    let timestamp: Date

    var body: some View {
        Text("\(text) · \(timestamp.formatted(date: .omitted, time: .shortened))")
            .font(Font.aven.meta)
            .foregroundStyle(Color.aven.mutedForeground)
            .accessibilityLabel("\(text), \(timestamp.formatted(date: .omitted, time: .shortened))")
    }
}

#if DEBUG
#Preview("Every item kind") {
    ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            UserBubble(text: "Users get logged out after an hour. Find out why and fix it, with a test.")
            ActivityGroupRow(
                summary: "",
                steps: [
                    AgentStep(id: "1", kind: .tool, label: "read_file", detail: "done", isLive: false, target: "src/auth/refresh.ts"),
                    AgentStep(id: "2", kind: .generation, label: "Thinking", detail: "", isLive: false),
                    AgentStep(id: "3", kind: .tool, label: "Running the tests", detail: "running", isLive: true, target: "bun test"),
                ])
            AgentMessageView(markdown: "Found it. `refreshToken()` keeps the old token, so the **second refresh** is rejected.")
            QuestionCard(question: "Rotate the refresh token on every request?\nOptions: Every request · Near expiry", isAnswered: false)
            QuestionCard(question: "Use an in-memory or Redis-backed limiter?", isAnswered: true)
            UserBubble(text: "Near expiry")
            MetaLine(text: "Secret saved: STAGING_DEPLOY_TOKEN", timestamp: PreviewData.now)
            RunFailureCard(message: "No provider is configured. Add an API key in the web app's settings.")
            SandboxPreparationRow(phase: .preparing)
            SandboxPreparationRow(phase: .ready)
            WorkingIndicator(startedAt: PreviewData.now.addingTimeInterval(-95))
        }
    }
    .previewCard()
}

#Preview("Steps, expanded") {
    ActivityGroupRow(
        summary: "",
        steps: [
            AgentStep(id: "1", kind: .generation, label: "Thinking", detail: "1.2s", isLive: false),
            AgentStep(
                id: "2", kind: .tool, label: "read_file", detail: "84ms", isLive: false, target: "src/auth/refresh.ts",
                toolName: "read_file"),
            AgentStep(
                id: "3", kind: .tool, label: "Editing the refresh flow", detail: "0.3s", isLive: false, target: "src/auth/refresh.ts",
                toolName: "edit"),
            AgentStep(
                id: "4", kind: .tool, label: "exec_command", detail: "failed", isLive: false, target: "bun test", toolName: "exec_command"),
        ],
        isExpanded: true
    )
    .previewCard()
}

#Preview("Failure and working, AX3") {
    VStack(alignment: .leading, spacing: 14) {
        RunFailureCard(message: "Tests failed: 3 of 52")
        WorkingIndicator(startedAt: PreviewData.now.addingTimeInterval(-95))
    }
    .previewCard()
    .dynamicTypeSize(.accessibility3)
}
#endif
