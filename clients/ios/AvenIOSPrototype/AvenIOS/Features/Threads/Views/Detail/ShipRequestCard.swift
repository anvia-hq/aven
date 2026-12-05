import SwiftUI

struct ShipRequestCard: View {
    let state: ShipRequestState
    var refresh: () -> Void = {}
    var openChecks: (PullRequestRef) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            Label("Ship request", systemImage: "arrow.up.right.circle")
                .font(Font.aven.message.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            switch state {
            case .accepted:
                status("Request accepted", icon: "checkmark.circle", id: "shipCardAccepted")
                detail("Waiting for the agent to start.")
            case .running:
                status("Shipping changes", icon: "arrow.clockwise.circle", id: "shipCardRunning")
                detail("The agent is working on the pull request.")
            case .failed(let message):
                status("Ship failed", icon: "exclamationmark.circle", id: "shipCardFailed")
                detail(message)
            case .awaitingResult:
                status("Waiting for a pull request", icon: "clock", id: "shipCardWaiting")
                detail("Aven hasn’t confirmed a pull request for this request yet.")
                Button("Refresh thread", action: refresh)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("shipCardRefresh")
            case .confirmed(let pullRequest):
                status("Pull request confirmed", icon: "checkmark.circle.fill", id: "shipCardConfirmed")
                Button {
                    openChecks(pullRequest)
                } label: {
                    Label("PR #\(pullRequest.number) and checks", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("shipCardChecks.\(pullRequest.number)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(AvenSpacing.sm)
        .foregroundStyle(Color.aven.foreground)
        .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.bubbleRadius))
    }

    private func status(_ title: String, icon: String, id: String) -> some View {
        Label(title, systemImage: icon)
            .font(Font.aven.caption.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityIdentifier(id)
    }

    private func detail(_ message: String) -> some View {
        Text(message)
            .font(Font.aven.caption)
            .foregroundStyle(Color.aven.foregroundSoft)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
#Preview("Accepted and running") {
    VStack {
        ShipRequestCard(state: .accepted)
        ShipRequestCard(state: .running)
    }
    .previewChrome()
}

#Preview("Failed and awaiting result") {
    VStack {
        ShipRequestCard(state: .failed("The runner couldn’t push these changes."))
        ShipRequestCard(state: .awaitingResult)
    }
    .previewChrome()
}

#Preview("PR confirmed at AX3") {
    if let url = URL(string: "https://github.com/example/repo/pull/42") {
        ShipRequestCard(state: .confirmed(.init(number: 42, url: url, state: .draft)))
            .dynamicTypeSize(.accessibility3)
            .previewChrome()
    }
}
#endif
