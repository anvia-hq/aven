import AvenKit
import SwiftUI

struct MessageView: View {
    let message: Message
    var live: Bool = false

    var body: some View {
        if message.role == .user {
            userBubble
        } else {
            assistantTurn
        }
    }

    private var userBubble: some View {
        let text = message.parts.compactMap { part -> String? in
            if case .text(let value) = part { return value }
            return nil
        }.joined(separator: "\n")

        return HStack {
            Spacer(minLength: 48)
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
