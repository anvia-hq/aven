import SwiftUI
import Testing
import UIKit

@testable import AvenIOS

/// WCAG 2.x relative luminance checks for the palette (PRD §12).
@Suite("Color contrast")
struct ColorContrastTests {
    enum Appearance: CaseIterable {
        case light, dark, highLight, highDark

        var scheme: ColorScheme { self == .dark || self == .highDark ? .dark : .light }
        var increased: Bool { self == .highDark || self == .highLight }

        var traits: UITraitCollection {
            UITraitCollection(traitsFrom: [
                UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light),
                UITraitCollection(accessibilityContrast: increased ? .high : .normal),
            ])
        }
    }

    private static let normalSurfaces: [(String, Color)] = [
        ("background", Color.aven.background), ("card", Color.aven.card),
        ("raised", Color.aven.raised), ("control", Color.aven.control),
    ]

    private static let tintedSurfaces: [(String, Color)] = [
        ("needs you", Color.aven.needsYouFill), ("addition", Color.aven.doneFill),
        ("deletion", Color.aven.failedFill), ("hunk", Color.aven.runningFill),
    ]

    @Test(arguments: Appearance.allCases)
    func textReadsOnItsSurfaces(_ appearance: Appearance) {
        let text = [
            ("foreground", Color.aven.foreground), ("foregroundSoft", Color.aven.foregroundSoft),
            ("mutedForeground", Color.aven.mutedForeground),
        ]
        for (name, ink) in text {
            for (surfaceName, surface) in Self.normalSurfaces + Self.tintedSurfaces {
                let ratio = contrast(ink, surface, in: appearance)
                #expect(ratio >= 4.5, "\(appearance): \(name) on \(surfaceName) is \(ratio)")
            }
        }
    }

    @Test(arguments: Appearance.allCases, SessionStatus.allCases)
    func statusTintReadsOnItsPillAndCard(_ appearance: Appearance, _ status: SessionStatus) {
        #expect(contrast(status.tint, status.fill, in: appearance) >= 4.5)
        #expect(contrast(status.tint, Color.aven.card, in: appearance) >= 4.5)
    }

    @Test(arguments: Appearance.allCases)
    func semanticInksAndActionsReadOnTheirFills(_ appearance: Appearance) {
        let pairs: [(Color, Color)] = [
            (Color.aven.onNeedsYou, Color.aven.needsYou),
            (Color.aven.onPrimary, Color.aven.primary),
            (Color.aven.info, Color.aven.runningFill),
            (Color.aven.success, Color.aven.doneFill),
            (Color.aven.destructive, Color.aven.failedFill),
        ]
        for (ink, surface) in pairs {
            #expect(contrast(ink, surface, in: appearance) >= 4.5)
        }
    }

    @Test(arguments: [Appearance.highLight, .highDark])
    func increasedContrastStrengthensTextAndSeparators(_ appearance: Appearance) {
        let standard: Appearance = appearance.scheme == .dark ? .dark : .light
        let card = Color.aven.card
        let muted = Color.aven.mutedForeground
        #expect(contrast(muted, card, in: appearance) > contrast(muted, card, in: standard))
        #expect(contrast(Color.aven.border, card, in: appearance) >= 3)
        #expect(contrast(Color.aven.borderStrong, Color.aven.raised, in: appearance) >= 3)
        for status in SessionStatus.allCases {
            #expect(contrast(status.line, status.fill, in: appearance) >= 3)
        }
    }

    @Test func resolvesDistinctSwiftUISurfacesAndMatchesReferenceContrast() {
        #expect(luminance(Color.aven.background, in: .light) > 0.95)
        #expect(luminance(Color.aven.background, in: .dark) < 0.02)
        #expect(abs(contrast(.white, .black, in: .light) - 21) < 0.01)
        #expect(abs(contrast(Color(hex: 0x777777), .white, in: .light) - 4.48) < 0.01)
    }

    private func contrast(_ lhs: Color, _ rhs: Color, in appearance: Appearance) -> Double {
        let left = luminance(lhs, in: appearance)
        let right = luminance(rhs, in: appearance)
        return (max(left, right) + 0.05) / (min(left, right) + 0.05)
    }

    private func luminance(_ color: Color, in appearance: Appearance) -> Double {
        var environment = EnvironmentValues()
        environment.colorScheme = appearance.scheme
        let resolvedColor = appearance.increased ? Color(uiColor: UIColor(color).resolvedColor(with: appearance.traits)) : color
        let rgb = resolvedColor.resolve(in: environment)
        return 0.2126 * Double(rgb.linearRed) + 0.7152 * Double(rgb.linearGreen) + 0.0722 * Double(rgb.linearBlue)
    }
}
