import CoreText
import SwiftUI

/// Type follows Aven (PRD §10, decision 0110 upstream): the system font (SF Pro) for all UI text,
/// and Geist Mono (bundled, OFL) for code, paths, branches, models and numbers. System styles
/// scale with Dynamic Type on their own; Geist Mono is tied to a text style with `relativeTo:`.
enum AvenFontName {
    static let mono = "GeistMono-Regular"
    static let monoMedium = "GeistMono-Medium"
}

struct AvenFonts: Sendable {
    /// Panel and banner titles.
    let panelTitle = Font.callout.weight(.semibold)
    /// Rows, step labels, question text.
    let body = Font.subheadline
    /// Section titles on the board ("Running").
    let sectionTitle = Font.subheadline.weight(.semibold)
    /// Agent prose in a thread.
    let message = Font.subheadline
    let caption = Font.footnote
    let chip = Font.footnote.weight(.medium)
    let pill = Font.caption.weight(.medium)
    let button = Font.subheadline.weight(.medium)

    /// Data: paths, models, durations, counts, host names.
    let meta = Font.custom(AvenFontName.mono, size: 12, relativeTo: .caption)
    let metaMedium = Font.custom(AvenFontName.monoMedium, size: 12, relativeTo: .caption)
    let timer = Font.custom(AvenFontName.monoMedium, size: 13, relativeTo: .footnote)
    /// Code spans: branches, hashes, function names, PR numbers.
    let code = Font.custom(AvenFontName.mono, size: 12, relativeTo: .caption)
}

extension Font {
    static let aven = AvenFonts()
}

enum AvenFontRegistry {
    /// Registers the TTFs shipped in the app bundle (Geist Mono). Call once at launch, before
    /// any view asks for it.
    static func registerBundledFonts(bundle: Bundle = .main) {
        let urls =
            (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
            + (bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
        for url in Set(urls) {
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
