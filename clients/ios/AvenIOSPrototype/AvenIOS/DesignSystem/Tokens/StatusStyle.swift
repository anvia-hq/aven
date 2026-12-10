import SwiftUI

/// Visual mapping for statuses (PRD v0.2 §7). Every status has a label and a symbol so meaning
/// never depends on colour alone.
extension SessionStatus {
    var label: String {
        switch self {
        case .notStarted: "Not started"
        case .running: "Running"
        case .needsInput: "Needs you"
        case .failed: "Failed"
        case .idle: "Idle"
        }
    }

    var symbolName: String {
        switch self {
        case .notStarted: "circle.dashed"
        case .running: "arrow.triangle.2.circlepath"
        case .needsInput: "questionmark.bubble"
        case .failed: "xmark"
        case .idle: "checkmark"
        }
    }

    /// Text and icon colour.
    var tint: Color {
        switch self {
        case .notStarted, .idle: Color.aven.mutedForeground
        case .running: Color.aven.running
        case .needsInput: Color.aven.needsYou
        case .failed: Color.aven.failed
        }
    }

    /// Pill fill.
    var fill: Color {
        switch self {
        case .notStarted, .idle: Color.aven.raised
        case .running: Color.aven.runningFill
        case .needsInput: Color.aven.needsYouFill
        case .failed: Color.aven.failedFill
        }
    }

    /// Pill hairline.
    var line: Color {
        switch self {
        case .notStarted, .idle: Color.aven.borderStrong
        case .running: Color.aven.runningLine
        case .needsInput: Color.aven.needsYouLine
        case .failed: Color.aven.failedLine
        }
    }
}

extension PendingInput.Kind {
    var symbolName: String {
        switch self {
        case .question: "questionmark.bubble"
        case .secret: "key"
        }
    }

    /// "Asks", "Needs a secret".
    var verb: String {
        switch self {
        case .question: "Asks"
        case .secret: "Needs a secret"
        }
    }
}

extension ThreadGroup {
    /// Short label for the filter chips.
    var chipLabel: String {
        switch self {
        case .needsInput: "Needs you"
        case .running: "Running"
        case .failed: "Failed"
        case .idle: "Idle"
        case .archived: "Archived"
        }
    }
}

extension HostConnectionState {
    var label: String {
        switch self {
        case .online: "online"
        case .connecting: "connecting…"
        case .offline: "offline"
        case .authExpired: "sign-in expired"
        case .incompatible: "incompatible version"
        }
    }

    /// Short next step for states the user has to fix.
    var actionHint: String? {
        switch self {
        case .online, .connecting: nil
        case .offline: "Showing cached threads"
        case .authExpired: "Sign in again"
        case .incompatible: "Update the app or the server"
        }
    }

    var symbolName: String {
        switch self {
        case .online: "circle.fill"
        case .connecting: "antenna.radiowaves.left.and.right"
        case .offline: "wifi.slash"
        case .authExpired: "key.slash"
        case .incompatible: "exclamationmark.triangle"
        }
    }

    var tint: Color {
        switch self {
        case .online: Color.aven.done
        case .connecting: Color.aven.running
        case .offline: Color.aven.mutedForeground
        case .authExpired, .incompatible: Color.aven.needsYou
        }
    }
}

extension AgentStep.Kind {
    /// Short tag shown before the step label, as in Anvia's trace tree.
    var tag: String {
        switch self {
        case .generation: "gen"
        case .tool: "tool"
        case .question: "ask"
        }
    }

    var spokenName: String {
        switch self {
        case .generation: "Generation"
        case .tool: "Tool"
        case .question: "Question"
        }
    }
}

extension ThreadState {
    var label: String {
        switch self {
        case .open: "Open"
        case .snoozed: "Snoozed"
        case .archived: "Archived"
        }
    }

    var symbolName: String {
        switch self {
        case .open: "tray"
        case .snoozed: "moon.zzz"
        case .archived: "archivebox"
        }
    }
}
