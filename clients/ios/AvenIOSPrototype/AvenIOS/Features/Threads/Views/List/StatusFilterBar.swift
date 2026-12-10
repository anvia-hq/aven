import SwiftUI

/// Filter pills. Tapping the selected chip again clears the filter.
struct StatusFilterBar: View {
    @Binding var selection: ThreadGroup?
    let counts: [ThreadGroup: Int]

    /// "All" counts what the default list shows: everything but snoozed and archived threads.
    private var total: Int { counts.filter { $0.key != .archived }.values.reduce(0, +) }

    /// Order follows the board: what needs you, what runs, what failed, the rest, then the
    /// snoozed and archived threads kept out of the default list.
    private static let order: [ThreadGroup] = ThreadGroup.statusGroups + [.archived]

    /// Hide groups with nothing in them, but keep the selected one visible.
    private var visibleGroups: [ThreadGroup] {
        Self.order.filter { counts[$0, default: 0] > 0 || $0 == selection }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                FilterChip(title: "All", count: total, isSelected: selection == nil) {
                    selection = nil
                }
                .accessibilityIdentifier("filter.all")

                ForEach(visibleGroups) { group in
                    FilterChip(title: group.chipLabel, count: counts[group, default: 0], isSelected: selection == group) {
                        selection = selection == group ? nil : group
                    }
                    .accessibilityIdentifier("filter.\(group.rawValue)")
                }
            }
        }
        .scrollClipDisabled()
    }
}

private struct FilterChip: View {
    let title: String
    let count: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                    .foregroundStyle(isSelected ? Color.aven.background : Color.aven.foregroundSoft)
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? Color.aven.background.opacity(0.65) : Color.aven.mutedForeground)
            }
            .font(Font.aven.chip)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isSelected ? Color.aven.foreground : Color.aven.card,
                in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 2, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 2, style: .continuous)
                    .strokeBorder(isSelected ? Color.aven.foreground : Color.aven.border, lineWidth: 1)
            }
            .frame(minHeight: AvenSpacing.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(title), \(count) threads")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Filter chips") {
    @Previewable @State var selection: ThreadGroup? = nil
    StatusFilterBar(selection: $selection, counts: [.needsInput: 2, .running: 3, .failed: 1, .idle: 4, .archived: 2])
        .previewCard()
}

#Preview("Filter chips, one selected") {
    @Previewable @State var selection: ThreadGroup? = .failed
    StatusFilterBar(selection: $selection, counts: [.needsInput: 2, .running: 3, .failed: 1, .idle: 4])
        .previewCard()
}
#endif
