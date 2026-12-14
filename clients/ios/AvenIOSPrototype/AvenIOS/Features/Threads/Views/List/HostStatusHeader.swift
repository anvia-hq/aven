import SwiftUI

/// Server card under the search field (PRD v0.2 F-02, F-04): which Aven server, whether it is
/// reachable, how many runners are online, how much is running, and the busiest runner's load.
struct HostStatusHeader: View {
    let host: Host
    let runningCount: Int
    var workspaceName: String? = nil
    let onTap: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: AvenSpacing.xs) {
                indicator
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.name)
                        .font(Font.aven.pill)
                        .foregroundStyle(Color.aven.foreground)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    if let workspaceName {
                        Text(workspaceName)
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.foregroundSoft)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    }
                    Text(line)
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let metrics = host.metrics, host.connectionState == .online, !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 6) {
                        MiniMeter(label: "CPU", value: metrics.cpu)
                        MiniMeter(label: "MEM", value: metrics.memory)
                        MiniMeter(label: "DSK", value: metrics.disk)
                    }
                    .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.aven.mutedForeground)
            }
            .padding(.horizontal, AvenSpacing.sm)
            .padding(.vertical, AvenSpacing.xs)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                    .strokeBorder(Color.aven.border, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Shows server and runners")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("hostStatusHeader")
    }

    @ViewBuilder
    private var indicator: some View {
        switch host.connectionState {
        case .online:
            Circle()
                .fill(Color.aven.done)
                .frame(width: 7, height: 7)
                .background(Circle().fill(Color.aven.doneLine).frame(width: 13, height: 13))
                .frame(width: 13, height: 13)
        case .connecting:
            ProgressView().controlSize(.mini)
        default:
            Image(systemName: host.connectionState.symbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(host.connectionState.tint)
        }
    }

    private var accessibilityText: String {
        var text = "Server \(host.name), \(host.connectionState.label)"
        if let workspaceName { text += ", workspace \(workspaceName)" }
        if host.connectionState == .online {
            if host.runnerCount > 0 { text += ", \(host.onlineRunnerCount) of \(host.runnerCount) runners online" }
            text += ", \(runningCount) running"
        }
        if let metrics = host.metrics, host.connectionState == .online {
            text += ", CPU \(Int(metrics.cpu * 100)) percent, memory \(Int(metrics.memory * 100)) percent"
        }
        return text
    }

    private var line: String {
        var parts = [host.connectionState.label]
        if host.connectionState == .online {
            if host.runnerCount > 0 { parts.append("\(host.onlineRunnerCount)/\(host.runnerCount) runners") }
            parts.append("\(runningCount) running")
        } else if let hint = host.connectionState.actionHint {
            parts.append(hint)
        }
        return parts.joined(separator: " · ")
    }
}

#if DEBUG
#Preview("All connection states") {
    VStack(spacing: 6) {
        ForEach(HostConnectionState.allCases, id: \.self) { state in
            HostStatusHeader(host: PreviewData.host(state), runningCount: 2) {}
        }
    }
    .previewCard()
}
#endif
