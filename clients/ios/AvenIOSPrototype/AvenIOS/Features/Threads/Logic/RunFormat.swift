import Foundation

/// Text formats for runs: elapsed time, token counts, ages.
enum RunFormat {
    /// "9:12", "41:03", "1:02:45".
    static func elapsed(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Spoken form for VoiceOver: "9 minutes", "1 hour 2 minutes".
    static func spokenElapsed(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let components = DateComponents(hour: total / 3600, minute: (total % 3600) / 60, second: total < 60 ? total : 0)
        return DateComponentsFormatter.localizedString(from: components, unitsStyle: .full) ?? "\(total) seconds"
    }

    /// "18.4k tok", "920 tok".
    static func tokens(_ count: Int) -> String {
        if count >= 1000 {
            let thousands = Double(count) / 1000
            return String(format: thousands >= 100 ? "%.0fk tok" : "%.1fk tok", thousands)
        }
        return "\(count) tok"
    }

    /// Compact age for the Earlier list: "30s", "5m", "3h", "2d".
    static func age(of date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        switch seconds {
        case ..<60: return "\(seconds)s"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86_400: return "\(seconds / 3600)h"
        default: return "\(seconds / 86_400)d"
        }
    }

    /// "aven-agents · gpt-5.6 · 18.4k tok"
    /// Token counts for the info sheet: "47.4K", "1M", "4.5M", "920".
    static func compact(_ count: Int) -> String {
        func trimmed(_ value: Double, _ suffix: String) -> String {
            let text = String(format: value >= 100 ? "%.0f" : "%.1f", value)
            return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + suffix
        }
        switch count {
        case 1_000_000...: return trimmed(Double(count) / 1_000_000, "M")
        case 1_000...: return trimmed(Double(count) / 1_000, "K")
        default: return "\(count)"
        }
    }

    static func runMeta(for session: SessionSummary) -> String {
        var parts = [session.projectName]
        if let model = session.modelName { parts.append(model) }
        if let tokens = session.tokenCount { parts.append(RunFormat.tokens(tokens)) }
        return parts.joined(separator: " · ")
    }
}
