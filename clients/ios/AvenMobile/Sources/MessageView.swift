import AvenKit
import SwiftUI

struct MessageView: View {
    let message: Message
    var live: Bool = false

    var body: some View {
        if message.role == .user {
            userMessageView
        } else {
            assistantTurn
        }
    }

    @ViewBuilder
    private var userMessageView: some View {
        let rawText = message.parts.compactMap { part -> String? in
            if case .text(let value) = part { return value }
            return nil
        }.joined(separator: "\n")

        switch UserMessageContent.parse(rawText) {
        case .hidden:
            EmptyView()
        case .compaction(let label):
            HStack(spacing: 12) {
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
                Text(label)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground)
                    .fixedSize()
                Rectangle()
                    .fill(Theme.border)
                    .frame(height: 1)
            }
            .padding(.vertical, 8)
        case .continued(let line):
            Text(line)
                .font(.footnote)
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        case .shipRequest:
            HStack {
                Spacer(minLength: 48)
                HStack(spacing: 12) {
                    Image(systemName: "paperplane.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primaryForeground)
                        .frame(width: 34, height: 34)
                        .background(Theme.primary, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ship this thread")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.foreground)
                        Text("Commit, push and open a pull request")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, 16)
                .padding(.vertical, 8)
                .background(Theme.card, in: Capsule())
                .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
            }
        case .person(let driver, let text):
            userBubble(driver: driver, text: text)
        }
    }

    private func userBubble(driver: String?, text: String) -> some View {
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 4) {
                if let driver {
                    Text(driver)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.horizontal, 4)
                }
                Text(text)
                    .font(.body)
                    .foregroundStyle(Theme.foreground)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(
                            colors: [Theme.userBubbleFrom, Theme.userBubbleTo],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .liquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
            }
        }
    }

    private var assistantTurn: some View {
        let blocks = AssistantBlockBuilder.blocks(from: message.parts)
        let folded = AssistantBlockBuilder.foldedSteps(from: blocks)

        return VStack(alignment: .leading, spacing: 10) {
            if let folded {
                WorkedStepsView(steps: folded.steps, live: live)
                ForEach(folded.kept) { block in
                    AssistantBlockView(block: block, live: false)
                }
                AssistantBlockView(block: folded.answer, live: live)
            } else {
                ForEach(blocks) { block in
                    AssistantBlockView(block: block, live: live)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
