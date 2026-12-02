import Foundation

public struct ProfileDay: Codable, Equatable, Sendable {
    public var date: String
    public var tokens: Int

    public init(date: String, tokens: Int) {
        self.date = date
        self.tokens = tokens
    }
}

public struct ProfileStats: Codable, Equatable, Sendable {
    public var today: String
    public var threads: Int
    public var longestThreadMs: Double
    public var currentStreakDays: Int
    public var longestStreakDays: Int
    public var tokens: Int
    public var days: [ProfileDay]

    public init(
        today: String, threads: Int, longestThreadMs: Double, currentStreakDays: Int,
        longestStreakDays: Int, tokens: Int, days: [ProfileDay]
    ) {
        self.today = today
        self.threads = threads
        self.longestThreadMs = longestThreadMs
        self.currentStreakDays = currentStreakDays
        self.longestStreakDays = longestStreakDays
        self.tokens = tokens
        self.days = days
    }
}

public struct HeatmapCell: Equatable, Sendable {
    public var date: String
    public var tokens: Int
}

public struct HeatmapWeek: Equatable, Sendable {
    public var label: String?
    public var cells: [HeatmapCell?]
}

public enum ProfileActivity {
    public static let heatmapWeeks = 53
    public static let windowDays = heatmapWeeks * 7

    private static let day: TimeInterval = 86_400
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func parse(_ date: String) -> Date? {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func format(_ time: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: time)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func handle(name: String, email: String) -> String {
        let fromName = String(
            name.lowercased().unicodeScalars
                .filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
                .map(Character.init)
                .prefix(24))
        if !fromName.isEmpty { return fromName }
        let local = email.split(separator: "@").first.map(String.init) ?? ""
        return local.isEmpty ? "you" : local
    }

    public static func spanLabel(ms: Double) -> String {
        if ms <= 0 { return "—" }
        let minutes = (ms / 60_000).rounded()
        if minutes < 60 { return "\(Int(max(1, minutes)))m" }
        let hours = ms / 3_600_000
        if hours < 24 { return String(format: "%.1fh", hours) }
        let days = Int(hours / 24)
        let rest = Int((hours - Double(days) * 24).rounded())
        return rest > 0 ? "\(days)d \(rest)h" : "\(days)d"
    }

    public static func compactNumber(_ value: Int) -> String {
        let magnitude = abs(Double(value))
        let units: [(Double, String)] = [(1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")]
        guard let unit = units.first(where: { magnitude >= $0.0 }) else { return "\(value)" }
        let scaled = (Double(value) / unit.0 * 10).rounded() / 10
        let text = scaled == scaled.rounded() ? String(Int(scaled)) : String(scaled)
        return text + unit.1
    }

    public static func chartDate(_ date: String) -> String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return date }
        return "\(months[parts[1] - 1]) \(parts[2])"
    }

    public static func series(days: [ProfileDay], today: String, windowDays: Int = windowDays)
        -> (dates: [String], values: [Int])
    {
        guard let end = parse(today) else { return ([], []) }
        let byDate = Dictionary(days.map { ($0.date, $0.tokens) }, uniquingKeysWith: { $1 })
        let oldest = days.first.flatMap { parse($0.date) } ?? end
        let start = max(oldest, end.addingTimeInterval(-Double(windowDays - 1) * day))
        var dates: [String] = []
        var values: [Int] = []
        var time = start
        while time <= end {
            let date = format(time)
            dates.append(date)
            values.append(byDate[date] ?? 0)
            time = time.addingTimeInterval(day)
        }
        return (dates, values)
    }

    public static func weeks(days: [ProfileDay], today: String, count: Int = heatmapWeeks) -> [HeatmapWeek] {
        guard let end = parse(today) else { return [] }
        let byDate = Dictionary(days.map { ($0.date, $0.tokens) }, uniquingKeysWith: { $1 })
        let weekday = calendar.component(.weekday, from: end) - 1
        let firstSunday = end.addingTimeInterval(-Double(weekday) * day - Double(count - 1) * 7 * day)
        var result: [HeatmapWeek] = []
        var month = -1
        for week in 0..<count {
            let start = firstSunday.addingTimeInterval(Double(week) * 7 * day)
            let monthOf = calendar.component(.month, from: start) - 1
            let cells: [HeatmapCell?] = (0..<7).map { row in
                let time = start.addingTimeInterval(Double(row) * day)
                if time > end { return nil }
                let date = format(time)
                return HeatmapCell(date: date, tokens: byDate[date] ?? 0)
            }
            result.append(HeatmapWeek(label: monthOf == month ? nil : months[monthOf], cells: cells))
            month = monthOf
        }
        return result
    }

    public static func level(tokens: Int, most: Int) -> Int {
        if tokens <= 0 { return 0 }
        let share = Double(tokens) / Double(max(1, most))
        if share > 0.75 { return 4 }
        if share > 0.5 { return 3 }
        if share > 0.25 { return 2 }
        return 1
    }
}
