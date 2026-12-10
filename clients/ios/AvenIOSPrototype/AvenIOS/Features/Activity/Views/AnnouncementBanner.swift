import SwiftUI

struct AnnouncementBanner: View {
    let announcement: ActivityAnnouncement
    let openFocus: AccessibilityFocusState<Bool>.Binding
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            Button(action: onOpen) {
                HStack(alignment: .top, spacing: AvenSpacing.xs) {
                    Image(systemName: "megaphone")
                        .font(Font.aven.body)
                        .foregroundStyle(Color.aven.info)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
                        Text(announcement.title)
                            .font(Font.aven.panelTitle)
                            .foregroundStyle(Color.aven.foreground)
                        Text(announcement.summary)
                            .font(Font.aven.body)
                            .foregroundStyle(Color.aven.foregroundSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.aven.mutedForeground)
                        .accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: AvenSpacing.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Announcement: \(announcement.title). \(announcement.summary)"))
            .accessibilityHint("Opens announcement details")
            .accessibilityIdentifier("announcement.open")
            .accessibilityFocused(openFocus)

            Button("Dismiss", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityLabel("Dismiss announcement")
                .accessibilityIdentifier("announcement.dismiss")
        }
        .padding(AvenSpacing.sm)
        .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius))
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.cardRadius).strokeBorder(Color.aven.border, lineWidth: 1)
        }
    }
}

#if DEBUG
#Preview("Long announcement") {
    @Previewable @AccessibilityFocusState var isOpenFocused: Bool
    AnnouncementBanner(announcement: MockAnnouncements.long, openFocus: $isOpenFocused, onOpen: {}, onDismiss: {})
        .previewCard()
}

#Preview("Announcement, AX3") {
    @Previewable @AccessibilityFocusState var isOpenFocused: Bool
    ScrollView {
        AnnouncementBanner(announcement: MockAnnouncements.long, openFocus: $isOpenFocused, onOpen: {}, onDismiss: {})
    }
    .previewCard()
    .dynamicTypeSize(.accessibility3)
}
#endif
