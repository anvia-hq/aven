import SwiftUI

/// Mono text on a raised fill, for branches, hashes, function names and PR numbers.
struct CodeChip: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = Color.aven.foregroundSoft

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(Font.aven.code)
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.chipRadius, style: .continuous))
    }
}

#if DEBUG
#Preview("Code chips") {
    HStack {
        CodeChip(text: "aven/d3df9a69", systemImage: "arrow.triangle.branch")
        CodeChip(text: "#24", systemImage: "arrow.up.right")
        CodeChip(text: "refreshToken()")
    }
    .previewCard()
}
#endif
