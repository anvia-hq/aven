import SwiftUI

/// Aven's default dark theme from apps/platform/src/index.css (.dark), oklch tokens in sRGB.
enum Theme {
    static let background = Color(red: 0.103, green: 0.104, blue: 0.110)
    static let foreground = Color(red: 0.868, green: 0.869, blue: 0.878)
    static let card = Color(red: 0.121, green: 0.122, blue: 0.128)
    static let popover = Color(red: 0.130, green: 0.131, blue: 0.137)
    static let primary = Color(red: 0.907, green: 0.908, blue: 0.917)
    static let primaryForeground = Color(red: 0.068, green: 0.068, blue: 0.074)
    static let secondary = Color(red: 0.130, green: 0.131, blue: 0.137)
    static let muted = Color(red: 0.112, green: 0.113, blue: 0.119)
    static let mutedForeground = Color(red: 0.524, green: 0.525, blue: 0.533)
    static let border = Color.white.opacity(0.07)
    static let input = Color.white.opacity(0.12)
    static let destructive = Color(red: 0.970, green: 0.361, blue: 0.379)
    static let chart = Color(red: 0.16, green: 0.83, blue: 0.54)
    static let success = Color(red: 0.220, green: 0.815, blue: 0.501)
    static let meterLow = Color(red: 0.353, green: 0.651, blue: 0.961)
    static let meterBusy = Color(red: 0.961, green: 0.561, blue: 0.200)
    static let userBubbleFrom = Color(red: 0.132, green: 0.133, blue: 0.139)
    static let userBubbleTo = Color(red: 0.215, green: 0.216, blue: 0.222)
}

extension View {
    func themedScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .toolbarBackground(Theme.background, for: .navigationBar)
    }

    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func liquidGlassInteractive<S: Shape>(in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }

    @ViewBuilder
    func liquidGlassTinted<S: Shape>(_ tint: Color, in shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(tint), in: shape)
        } else {
            self.background(tint, in: shape)
        }
    }
}
