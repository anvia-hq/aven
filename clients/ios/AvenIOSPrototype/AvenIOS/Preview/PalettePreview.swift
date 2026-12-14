#if DEBUG
import SwiftUI

/// Shared component preview used by the canvas and the simulator palette proof.
struct PalettePreview: View {
    let scheme: ColorScheme

    private let file = PatchParser.files(
        in: """
            diff --git a/settings.swift b/settings.swift
            --- a/settings.swift
            +++ b/settings.swift
            @@ -1,2 +1,2 @@
             let title = "Aven"
            -let limit = 10
            +let limit = 20
            """)[0]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AvenSpacing.md) {
                Text("Aven palette").font(.largeTitle.bold()).foregroundStyle(Color.aven.foreground)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), alignment: .leading)], spacing: AvenSpacing.xs) {
                    ForEach(SessionStatus.allCases, id: \.self) { status in
                        StatusBadge(status: status)
                    }
                }
                .accessibilityIdentifier("palette.statuses")

                NoticeBanner(tone: .info, systemImage: "wifi.slash", message: Text("Showing cached threads"))
                NoticeBanner(tone: .warning, systemImage: "key.slash", message: Text("Sign in to keep following this server"))
                NoticeBanner(tone: .error, systemImage: "exclamationmark.triangle", message: Text("Couldn’t load changes"))

                VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                    Text("settings.swift").font(Font.aven.code).foregroundStyle(Color.aven.foregroundSoft)
                    FileDiffView(file: file)
                        .frame(height: 148)
                }
                .padding(AvenSpacing.sm)
                .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius))
                .overlay {
                    RoundedRectangle(cornerRadius: AvenSpacing.cardRadius)
                        .strokeBorder(Color.aven.borderStrong)
                }

                Button("Retry") {}
                    .font(Font.aven.button)
                    .foregroundStyle(Color.aven.onPrimary)
                    .padding(.horizontal, AvenSpacing.md)
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .background(Color.aven.primary, in: Capsule())
            }
            .padding(AvenSpacing.screenInset)
        }
        .background(Color.aven.background)
        .preferredColorScheme(scheme)
    }
}

#Preview("Light palette") {
    PalettePreview(scheme: .light)
}

#Preview("Dark palette") {
    PalettePreview(scheme: .dark)
}
#endif
