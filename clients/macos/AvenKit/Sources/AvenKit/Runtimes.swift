import Foundation

public enum MeterLevel: Equatable, Sendable {
    case low
    case busy
    case high
}

public struct MachineMetric: Equatable, Sendable, Identifiable {
    public var id: String { key }
    public var key: String
    public var label: String
    public var short: String
    public var percent: Int?
    public var detail: String
    public var level: MeterLevel

    public init(
        key: String,
        label: String,
        short: String,
        percent: Int?,
        detail: String
    ) {
        self.key = key
        self.label = label
        self.short = short
        self.percent = percent
        self.detail = detail
        self.level = RuntimesFormatting.meterLevel(percent)
    }
}

public enum RuntimesFormatting {
    public static let statsStaleSeconds: TimeInterval = 60
    public static let meterBusy = 60
    public static let meterHigh = 90
    public static let installScriptURL = "https://raw.githubusercontent.com/anvia-hq/aven/main/install.sh"

    public static func meterLevel(_ percent: Int?) -> MeterLevel {
        guard let percent, percent >= meterBusy else { return .low }
        return percent >= meterHigh ? .high : .busy
    }

    public static func isStatsStale(_ stats: RuntimeStats, now: Date = Date()) -> Bool {
        guard let reported = parseISO8601(stats.reportedAt) else { return true }
        return now.timeIntervalSince(reported) > statsStaleSeconds
    }

    public static func machineMetrics(for stats: RuntimeStats) -> [MachineMetric] {
        let cpuPercent = stats.cpuPercent.map { Int($0.rounded()) }
        let memPercent = share(used: stats.memoryUsedBytes, total: stats.memoryTotalBytes)
        let diskPercent = share(used: stats.diskUsedBytes, total: stats.diskTotalBytes)
        let coreWord = stats.cores == 1 ? "core" : "cores"

        return [
            MachineMetric(
                key: "cpu",
                label: "CPU",
                short: "CPU",
                percent: cpuPercent,
                detail: "\(stats.cores) \(coreWord)"
            ),
            MachineMetric(
                key: "memory",
                label: "Memory",
                short: "MEM",
                percent: memPercent,
                detail: storageUsage(used: stats.memoryUsedBytes, total: stats.memoryTotalBytes)
            ),
            MachineMetric(
                key: "disk",
                label: "Disk",
                short: "DSK",
                percent: diskPercent,
                detail: storageUsage(used: stats.diskUsedBytes, total: stats.diskTotalBytes)
            ),
        ]
    }

    public static func storageUsage(used: Double, total: Double) -> String {
        let gb: Double = 1024 * 1024 * 1024
        let tb = 1024.0 * gb
        if total < gb {
            return "\(fileSize(used)) of \(fileSize(total))"
        }
        let useTB = String(format: "%.1f", total / gb) == "1024.0" || total >= tb
        let scale = useTB ? tb : gb
        let label = useTB ? "TB" : "GB"
        return String(format: "%.1f of %.1f %@", used / scale, total / scale, label)
    }

    public static func fileSize(_ bytes: Double) -> String {
        if bytes < 1024 {
            return "\(Int(bytes.rounded())) B"
        }
        if bytes < 1024 * 1024 {
            return String(format: "%.1f KB", bytes / 1024)
        }
        return String(format: "%.1f MB", bytes / 1024 / 1024)
    }

    public static func timeAgo(_ iso: String?, now: Date = Date()) -> String {
        guard let iso, let date = parseISO8601(iso) else { return "Never" }
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 {
            return seconds == 1 ? "1 second ago" : "\(seconds) seconds ago"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return minutes == 1 ? "1 minute ago" : "\(minutes) minutes ago"
        }
        let hours = minutes / 60
        if hours < 24 {
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        }
        let days = hours / 24
        if days < 30 {
            return days == 1 ? "1 day ago" : "\(days) days ago"
        }
        let months = days / 30
        if months < 12 {
            return months == 1 ? "1 month ago" : "\(months) months ago"
        }
        let years = days / 365
        return years <= 1 ? "1 year ago" : "\(years) years ago"
    }

    public static func githubModeNote(mode: String, machine: RunnerGithub?) -> String {
        if mode == "person" {
            return "Each run acts as the person who sent the message, with the GitHub account they connected. Someone who has not connected one gets no GitHub on this runner, and the machine's own login is not used."
        }
        guard let machine else {
            return "Every run acts as whoever gh and git are signed in as on this machine, whoever sent the message. This runner has not said which login that is."
        }
        guard let login = machine.login else {
            return "Every run acts as whoever gh and git are signed in as on this machine, whoever sent the message. gh is not signed in here; git may still push with its own credentials."
        }
        return "Every run acts as @\(login), the login gh is signed in as on this machine, whoever sent the message."
    }

    public static func installCommand(serverURL: String, token: String) -> String {
        let base = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "curl -fsSL \(installScriptURL) | bash -s -- --runner --url \(base) --token \(token)"
    }

    private static func share(used: Double, total: Double) -> Int? {
        guard total > 0 else { return nil }
        let pct = min(100.0, (used / total) * 100.0)
        return Int(pct.rounded())
    }

    private static func parseISO8601(_ iso: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: iso) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: iso)
    }
}
