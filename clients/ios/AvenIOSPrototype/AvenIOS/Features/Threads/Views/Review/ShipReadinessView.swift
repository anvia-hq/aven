import SwiftUI

struct ShipReadinessView: View {
    let state: ShipReadiness
    var destination: ShipDestination?
    var submission: ShipSubmission = .idle
    var refreshing = false
    var onReview: (ShipDestination) -> Void = { _ in }
    var onRefresh: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            Text("Ship").font(Font.aven.message.weight(.semibold)).accessibilityAddTraits(.isHeader)
            switch submission {
            case .idle:
                readiness
            case .submitting:
                ProgressView("Submitting Ship request…").accessibilityIdentifier("shipSubmitting")
            case .accepted:
                status("Ship request accepted", systemImage: "checkmark.circle", identifier: "shipAccepted")
                explanation("Aven accepted the request. Pull request confirmation is still pending.")
            case .rejected(let reason):
                status("Ship request failed", systemImage: "exclamationmark.circle", identifier: "shipRejected")
                explanation(reason)
                recovery
            case .unconfirmed:
                status("Ship result unknown", systemImage: "questionmark.circle", identifier: "shipUnconfirmed")
                explanation("Aven may have received your request. Refresh Ship status before trying again.")
                recovery
            }
        }
        .foregroundStyle(Color.aven.foreground)
        .padding(.vertical, AvenSpacing.xs)
    }

    @ViewBuilder private var readiness: some View {
        switch state {
        case .checking:
            ProgressView("Checking Ship readiness…")
                .accessibilityIdentifier("shipChecking")
        case .ready(let workflow):
            status("Ready to ship", systemImage: "checkmark.circle", identifier: "shipReady")
            explanation(workflowDescription(workflow))
            if let destination {
                Button("Review Ship") {
                    onReview(destination)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.aven.primary)
                .foregroundStyle(Color.aven.onPrimary)
                .accessibilityIdentifier("reviewShip")
            } else {
                Text("The repository branch is unavailable.").font(Font.aven.caption)
            }
        case .noChanges:
            status("No unshipped changes", systemImage: "checkmark.circle", identifier: "shipNoChanges")
        case .busy(let reason):
            status("Ship busy", systemImage: "clock", identifier: "shipBusy")
            explanation(reason)
        case .blocked(let reason, let webURL):
            status("Ship unavailable", systemImage: "exclamationmark.circle", identifier: "shipBlocked")
            explanation(reason)
            if let webURL {
                Link(destination: webURL) {
                    Text("Open Aven on the web")
                        .font(Font.aven.message)
                        .underline()
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: AvenSpacing.minTapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.aven.info)
                .accessibilityIdentifier("shipOpenWeb")
            }
        }
    }

    @ViewBuilder private var recovery: some View {
        if refreshing {
            ProgressView("Refreshing Ship status…").accessibilityIdentifier("shipRefreshing")
        } else {
            switch state {
            case .busy(let reason), .blocked(let reason, _):
                Text(reason).font(Font.aven.caption).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("shipRecoveryReason")
            default:
                EmptyView()
            }
            Button("Refresh Ship status", action: onRefresh)
                .buttonStyle(.bordered)
                .accessibilityIdentifier("refreshShip")
        }
    }

    private func status(_ label: String, systemImage: String, identifier: String) -> some View {
        Label(label, systemImage: systemImage)
            .font(Font.aven.caption.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }

    private func explanation(_ reason: String) -> some View {
        Text(reason)
            .font(Font.aven.caption)
            .foregroundStyle(Color.aven.foregroundSoft)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("shipReason")
    }

    private func workflowDescription(_ workflow: ShipReadiness.Workflow) -> String {
        switch workflow {
        case .standard: "Uses Aven’s default workflow."
        case .repository: "Follows this repository’s Ship workflow."
        }
    }
}

#if DEBUG
#Preview("Checking") {
    ShipReadinessView(state: .checking).padding().previewChrome()
}

#Preview("Default workflow ready") {
    ShipReadinessView(state: .ready(.standard), destination: ShipDestination(session: PreviewData.idle)).padding().previewChrome()
}

#Preview("No changes and busy") {
    VStack(alignment: .leading) {
        ShipReadinessView(state: .noChanges)
        ShipReadinessView(state: .busy("Wait for the current run to finish before shipping its changes."))
    }
    .padding()
    .previewChrome()
}

#Preview("GitHub unavailable, AX3") {
    ShipReadinessView(
        state: .blocked(
            "Connect GitHub in Aven on the web to let this workspace open or update pull requests.",
            webURL: URL(string: "https://aven.example.com/api/github/connect"))
    )
    .padding()
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
