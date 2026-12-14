import SwiftUI

/// One runner in Settings: name, online or offline, and its load. Load older than a minute is
/// dimmed and marked "stale" (as on the web), so an old reading never passes for current.
struct RunnerRow: View {
    let runner: Runner
    var now: Date = .now

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStale: Bool { runner.hasStaleMetrics(now: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Name and status share a line; with large text the status gets its own, so
            // neither breaks mid-word.
            if dynamicTypeSize.isAccessibilitySize {
                name
                status
            } else {
                HStack(spacing: AvenSpacing.xs) {
                    name
                    Spacer(minLength: AvenSpacing.xs)
                    status
                }
            }
            if let metrics = runner.metrics {
                HStack(spacing: 6) {
                    MiniMeter(label: "CPU", value: metrics.cpu)
                    MiniMeter(label: "MEM", value: metrics.memory)
                    MiniMeter(label: "DSK", value: metrics.disk)
                    if isStale {
                        Text("stale")
                            .font(Font.aven.meta)
                            .foregroundStyle(Color.aven.mutedForeground)
                            .padding(.leading, 4)
                    }
                }
                .opacity(isStale ? 0.5 : 1)
            } else if !runner.isOnline, let lastSeen = runner.lastSeenAt {
                Text("Last seen \(lastSeen.formatted(.relative(presentation: .named)))")
                    .font(Font.aven.meta)
                    .foregroundStyle(Color.aven.mutedForeground)
            }
        }
        .font(Font.aven.body)
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.spokenText(for: runner, now: now))
        .accessibilityIdentifier("runner.\(runner.id)")
    }

    private var name: some View {
        Label {
            Text(runner.name).foregroundStyle(Color.aven.foreground)
        } icon: {
            Image(systemName: runner.isCloud ? "cloud" : "desktopcomputer")
                .foregroundStyle(Color.aven.mutedForeground)
        }
    }

    private var status: some View {
        Label(runner.isOnline ? "Online" : "Offline", systemImage: runner.isOnline ? "circle.fill" : "circle")
            .labelStyle(CompactLabelStyle())
            .font(Font.aven.caption)
            .foregroundStyle(runner.isOnline ? Color.aven.done : Color.aven.mutedForeground)
    }

    /// One sentence for VoiceOver: "build-box, online, CPU 64 percent, …, last reported 5 minutes ago".
    static func spokenText(for runner: Runner, now: Date) -> String {
        var parts = [runner.name]
        if runner.isCloud, runner.name != "Aven Cloud" { parts.append("Aven Cloud") }
        parts.append(runner.isOnline ? "online" : "offline")
        if let metrics = runner.metrics {
            parts.append("CPU \(percent(metrics.cpu)) percent")
            parts.append("memory \(percent(metrics.memory)) percent")
            parts.append("disk \(percent(metrics.disk)) percent")
            if runner.hasStaleMetrics(now: now), let reported = runner.metricsReportedAt {
                let age = RelativeDateTimeFormatter().localizedString(for: reported, relativeTo: now)
                parts.append("stale, last reported \(age)")
            }
        } else if !runner.isOnline, let lastSeen = runner.lastSeenAt {
            parts.append("last seen \(RelativeDateTimeFormatter().localizedString(for: lastSeen, relativeTo: now))")
        }
        return parts.joined(separator: ", ")
    }

    private static func percent(_ value: Double) -> Int { Int((value * 100).rounded()) }
}

#if DEBUG
#Preview("Runners") {
    let now = Date.now
    List {
        RunnerRow(
            runner: Runner(id: "1", name: "MacBook Pro", isOnline: true, metrics: HostMetrics(cpu: 0.12, memory: 0.21, disk: 0.55)),
            now: now)
        RunnerRow(
            runner: Runner(
                id: "2", name: "build-box", isOnline: true, metrics: HostMetrics(cpu: 0.64, memory: 0.48, disk: 0.31),
                metricsReportedAt: now.addingTimeInterval(-300)),
            now: now)
        RunnerRow(runner: Runner(id: "3", name: "Aven Cloud", isOnline: true, isCloud: true), now: now)
        RunnerRow(runner: Runner(id: "4", name: "old-vm", isOnline: false, lastSeenAt: now.addingTimeInterval(-3 * 3600)), now: now)
    }
    .scrollContentBackground(.hidden)
    .previewChrome()
}

#Preview("Runners, AX3") {
    List {
        RunnerRow(runner: Runner(id: "1", name: "MacBook Pro", isOnline: true, metrics: HostMetrics(cpu: 0.12, memory: 0.21, disk: 0.55)))
        RunnerRow(runner: Runner(id: "3", name: "Aven Cloud", isOnline: false, isCloud: true, lastSeenAt: .now.addingTimeInterval(-3600)))
    }
    .scrollContentBackground(.hidden)
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
