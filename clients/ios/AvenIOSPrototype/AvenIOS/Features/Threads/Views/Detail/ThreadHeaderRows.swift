import SwiftUI

/// Above the transcript while earlier messages are not loaded: a button, then a spinner, or why it
/// failed with Try again.
struct EarlierMessagesRow: View {
    let hidden: Int
    let isLoading: Bool
    let error: String?
    let load: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            if isLoading {
                ProgressView()
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .accessibilityLabel("Loading earlier messages")
            } else {
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .labelStyle(CompactLabelStyle())
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.failed)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(error == nil ? "Load earlier messages" : "Try again", action: load)
                    .buttonStyle(TapTargetStyle())
                    .font(Font.aven.chip)
                    .foregroundStyle(Color.aven.foreground)
                    .accessibilityHint("\(hidden) earlier messages")
                    .accessibilityIdentifier("loadEarlier")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// The thread's pull request under the header; a tap shows its checks.
struct PullRequestRow: View {
    let pullRequest: PullRequestRef
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AvenSpacing.xs) {
                Image(systemName: pullRequest.state?.symbolName ?? "arrow.triangle.pull")
                    .foregroundStyle(Color.aven.mutedForeground)
                Text("#\(pullRequest.number)")
                    .font(Font.aven.metaMedium)
                    .foregroundStyle(Color.aven.foreground)
                if let state = pullRequest.state {
                    Text(state.label).foregroundStyle(Color.aven.foregroundSoft)
                }
                Spacer(minLength: AvenSpacing.xs)
                Text("Checks").foregroundStyle(Color.aven.mutedForeground)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.aven.mutedForeground)
            }
            .font(Font.aven.caption)
            .padding(.horizontal, AvenSpacing.sm)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 4, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pull request \(pullRequest.number), \(pullRequest.state?.label ?? "")")
        .accessibilityHint("Shows its checks")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("pullRequestRow")
    }
}
