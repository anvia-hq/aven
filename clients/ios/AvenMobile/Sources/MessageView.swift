import AvenKit
import SwiftUI

struct MessageView: View {
    let message: Message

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
        let textParts = message.parts.compactMap { part -> String? in
            if case .text(let value) = part {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : value
            }
            return nil
        }

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(textParts.enumerated()), id: \.offset) { _, text in
                MarkdownTextView(text: text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownTextView: View {
    let text: String

    var body: some View {
        Group {
            if let attributed = try? AttributedString(
                markdown: text,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace
                )
            ) {
                Text(attributed)
            } else {
                Text(text)
            }
        }
        .font(.body)
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .textSelection(.enabled)
    }
}
