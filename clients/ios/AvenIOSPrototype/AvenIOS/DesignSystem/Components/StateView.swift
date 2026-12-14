import SwiftUI

/// A whole-screen or whole-section state: empty, no matches, signed out, failed to load.
/// Wraps the native `ContentUnavailableView` (PRD §10) so every screen uses the same icon colour,
/// text colours and button style.
struct StateView: View {
    struct Action {
        let title: LocalizedStringKey
        var isProminent = true
        var isDisabled = false
        var identifier: String?
        let perform: () -> Void
    }

    let title: LocalizedStringKey
    let systemImage: String
    let message: Text
    var action: Action?

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title).foregroundStyle(Color.aven.foreground)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(Color.aven.mutedForeground)
            }
        } description: {
            message.foregroundStyle(Color.aven.mutedForeground)
        } actions: {
            if let action {
                button(for: action)
            }
        }
    }

    @ViewBuilder
    private func button(for action: Action) -> some View {
        let button = Button(action.title, action: action.perform)
            .disabled(action.isDisabled)
            .accessibilityIdentifier(ifPresent: action.identifier)
        if action.isProminent {
            // Web's primary button: light fill, dark text. The app tint alone would put white
            // text on a near-white fill.
            button
                .buttonStyle(.borderedProminent)
                .tint(Color.aven.primary)
                .foregroundStyle(Color.aven.onPrimary)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

#if DEBUG
#Preview("Empty, with action") {
    StateView(
        title: "No threads yet",
        systemImage: "rectangle.stack",
        message: Text("Start a thread from one of your projects and it will show up here, live."),
        action: .init(title: "New thread") {}
    )
    .previewChrome()
}

#Preview("Error, retry") {
    StateView(
        title: "Couldn't load threads",
        systemImage: "exclamationmark.triangle",
        message: Text(AvenError.hostUnreachable.message),
        action: .init(title: "Retry") {}
    )
    .previewChrome()
}

#Preview("No matches, secondary action") {
    StateView(
        title: "No matching threads",
        systemImage: "magnifyingglass",
        message: Text("Nothing matches “redis” with the current filter."),
        action: .init(title: "Clear filters", isProminent: false) {}
    )
    .previewChrome()
}

#Preview("No action, AX3") {
    StateView(
        title: "Nothing needs you",
        systemImage: "checkmark.circle",
        message: Text("Questions, secret requests and failed runs show up here.")
    )
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
