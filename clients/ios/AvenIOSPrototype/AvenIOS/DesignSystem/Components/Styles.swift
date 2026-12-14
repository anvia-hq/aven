import SwiftUI

/// Subtle press feedback shared by the board's tappable surfaces.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// A text button whose whole 44 × 44 pt area takes the tap, not only its glyphs. A plain
/// `Button` with `.frame(minHeight:)` outside it still hit-tests on the text alone.
struct TapTargetStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TapTarget(configuration: configuration)
    }

    private struct TapTarget: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .frame(minWidth: AvenSpacing.minTapTarget, minHeight: AvenSpacing.minTapTarget)
                .contentShape(Rectangle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.4)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// Icon and title with a tight gap, for small inline labels.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

extension View {
    /// Sets the accessibility identifier only when there is one, so an empty value never hides
    /// an identifier set further up.
    @ViewBuilder
    func accessibilityIdentifier(ifPresent identifier: String?) -> some View {
        if let identifier {
            accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}
