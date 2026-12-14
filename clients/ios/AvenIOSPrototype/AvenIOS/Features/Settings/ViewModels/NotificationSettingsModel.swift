import Observation

/// The notification choice for one server profile on this device.
@MainActor
@Observable
final class NotificationSettingsModel {
    enum State: Equatable {
        case unsupported
        case off
        case pending(enabling: Bool)
        case enabled
        case failed
        case denied
    }

    private(set) var state: State
    private let changePreference: (Bool) async -> State

    init(state: State = .unsupported, changePreference: @escaping (Bool) async -> State = { _ in .unsupported }) {
        self.state = state
        self.changePreference = changePreference
    }

    func setEnabled(_ enabled: Bool) async {
        switch (state, enabled) {
        case (.off, true), (.failed, true), (.enabled, false): break
        default: return
        }
        let previous = state
        state = .pending(enabling: enabled)
        let result = await changePreference(enabled)
        state = Task.isCancelled ? previous : result
    }
}
