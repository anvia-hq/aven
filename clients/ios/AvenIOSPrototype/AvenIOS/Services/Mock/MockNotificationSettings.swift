enum MockNotificationSettings: String {
    case unsupported
    case notDetermined
    case allowed
    case denied
    case failsOnce

    @MainActor
    func makeModel() -> NotificationSettingsModel {
        switch self {
        case .unsupported: return NotificationSettingsModel()
        case .denied: return NotificationSettingsModel(state: .denied)
        case .notDetermined, .allowed, .failsOnce:
            var rejectsNextEnable = self == .failsOnce
            var awaitsPermission = self == .notDetermined
            return NotificationSettingsModel(state: .off) { enabled in
                let delay: Duration = enabled && awaitsPermission ? .seconds(7) : .milliseconds(600)
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return enabled ? .off : .enabled
                }
                guard enabled else { return .off }
                awaitsPermission = false
                if rejectsNextEnable {
                    rejectsNextEnable = false
                    return .failed
                }
                return .enabled
            }
        }
    }
}
