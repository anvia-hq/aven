import SwiftUI

struct AnnouncementDetailSheet: View {
    let announcement: ActivityAnnouncement

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AvenSpacing.md) {
                    Text(announcement.title)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.aven.foreground)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("announcement.title")
                    ForEach(Array(announcement.body.components(separatedBy: "\n\n").enumerated()), id: \.offset) { index, paragraph in
                        Text(paragraph)
                            .font(.body)
                            .foregroundStyle(Color.aven.foregroundSoft)
                            .accessibilityIdentifier("announcement.paragraph.\(index)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AvenSpacing.screenInset)
            }
            .background(Color.aven.background)
            .navigationTitle("Announcement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("announcement.done")
                }
            }
        }
    }
}

#if DEBUG
#Preview("Announcement details") {
    AnnouncementDetailSheet(announcement: MockAnnouncements.long)
        .previewChrome()
}

#Preview("Announcement details, AX3") {
    AnnouncementDetailSheet(announcement: MockAnnouncements.long)
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
