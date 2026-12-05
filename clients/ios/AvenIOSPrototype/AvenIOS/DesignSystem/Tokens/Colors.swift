import SwiftUI
import UIKit

/// Semantic colors for the iOS Aven palette. The light neutrals follow the upstream Aven
/// theme. Status inks are tuned against their filled surfaces, including amber for Needs you.
struct AvenPalette: Sendable {
    // MARK: Surfaces
    let background = Color.adaptive(light: 0xFBFBFD, dark: 0x1A1A1C)
    let card = Color.adaptive(light: 0xFFFFFF, dark: 0x1F1F21)
    let raised = Color.adaptive(light: 0xF1F1F4, dark: 0x252527)
    let control = Color.adaptive(light: 0xDEDEE3, dark: 0x3A3A3C)

    // MARK: Lines
    let border = Color.adaptive(light: 0xE0E0E4, dark: 0xFFFFFF, darkOpacity: 0.07, increased: (0x8B8B93, 0x787881))
    let borderStrong = Color.adaptive(light: 0xD6D6DC, dark: 0xFFFFFF, darkOpacity: 0.12, increased: (0x77777C, 0x888891))

    // MARK: Text
    let foreground = Color.adaptive(light: 0x161618, dark: 0xDDDEE0)
    let primary = Color.adaptive(light: 0x1A1A1C, dark: 0xE7E8EA)
    let onPrimary = Color.adaptive(light: 0xFBFBFD, dark: 0x111113)
    let foregroundSoft = Color.adaptive(light: 0x232326, dark: 0xD0D1D3)
    let mutedForeground = Color.adaptive(light: 0x59595D, dark: 0xA5A5A8, increased: (0x424248, 0xBDBDC1))
    var mutedOnTint: Color { mutedForeground }

    // MARK: Semantic
    let info = Color.adaptive(light: 0x185A9D, dark: 0x52A9FE)
    let success = Color.adaptive(light: 0x216341, dark: 0x38D080)
    let destructive = Color.adaptive(light: 0xA82836, dark: 0xF75C61)
    let warning = Color.adaptive(light: 0x855000, dark: 0xFAAB3F)
    let onWarning = Color.adaptive(light: 0xFFFFFF, dark: 0x111113)

    // MARK: Status
    var running: Color { info }
    let runningFill = Color.adaptive(light: 0xE9F2FC, dark: 0x212B37)
    let runningLine = Color.adaptive(light: 0xADCAE7, dark: 0x2B4560, increased: (0x185A9D, 0x52A9FE))

    var needsYou: Color { warning }
    var onNeedsYou: Color { onWarning }
    let needsYouFill = Color.adaptive(light: 0xFFF2DC, dark: 0x352B20)
    let needsYouLine = Color.adaptive(light: 0xDFC18A, dark: 0x5D4626, increased: (0x855000, 0xFAAB3F))

    var done: Color { success }
    let doneFill = Color.adaptive(light: 0xE8F4EB, dark: 0x1E3028)
    let doneLine = Color.adaptive(light: 0xAFD1BA, dark: 0x23513A, increased: (0x216341, 0x38D080))

    var failed: Color { destructive }
    let failedFill = Color.adaptive(light: 0xFCEAED, dark: 0x352224)
    let failedLine = Color.adaptive(light: 0xE7B4BC, dark: 0x5C2E31, increased: (0xA82836, 0xF75C61))

    // MARK: Token usage breakdown
    let usageInput = Color.adaptive(light: 0x317447, dark: 0x5AC576)
    let usageOutput = Color.adaptive(light: 0x993988, dark: 0xEB78E3)
    let usageCacheRead = Color.adaptive(light: 0x107278, dark: 0x30C8CF)
    let usageCacheWrite = Color.adaptive(light: 0x2465A5, dark: 0x50B0FF)
    let usageUncached = Color.adaptive(light: 0xAC3C3C, dark: 0xFF7871)
}

extension Color {
    static let aven = AvenPalette()

    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }

    /// A UIKit dynamic color resolves against the traits of the view or native chrome using it.
    fileprivate static func adaptive(
        light: UInt32, dark: UInt32, darkOpacity: CGFloat = 1, increased: (light: UInt32, dark: UInt32)? = nil
    ) -> Color {
        Color(
            uiColor: UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                let high = traits.accessibilityContrast == .high ? increased : nil
                let hex = isDark ? high?.dark ?? dark : high?.light ?? light
                return UIColor(
                    red: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: isDark && high == nil ? darkOpacity : 1
                )
            })
    }
}
