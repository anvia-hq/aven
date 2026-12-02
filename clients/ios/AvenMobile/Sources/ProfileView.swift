import AvenKit
import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var stats: ProfileStats?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let user = model.session?.user {
                    ProfileHeaderView(user: user)
                }
                if failed {
                    Text("Your activity could not be loaded. Pull to refresh to try again.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                } else if let stats {
                    ProfileStatsGrid(stats: stats)
                    ActivityHeatmapView(days: stats.days, today: stats.today)
                    TokensChartView(days: stats.days, today: stats.today, tokens: stats.tokens)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbarBackground(Theme.background, for: .navigationBar)
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard let client = model.client else { return }
        do {
            stats = try await client.profileStats()
            failed = false
        } catch {
            if stats == nil { failed = true }
        }
    }
}

private struct ProfileHeaderView: View {
    let user: SessionUser

    var body: some View {
        HStack(spacing: 16) {
            avatar
            VStack(alignment: .leading, spacing: 2) {
                Text(user.name)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Text("@\(ProfileActivity.handle(name: user.name, email: user.email))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            NavigationLink {
                AccountSettingsView()
            } label: {
                Image("myna-edit")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 40, height: 40)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.input))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit profile")
        }
    }

    private var avatar: some View {
        ZStack {
            Circle().fill(Theme.muted)
            Text(initials)
                .font(.title3.weight(.medium))
                .foregroundStyle(Theme.foreground)
            if let image = user.image, let url = URL(string: image) {
                AsyncImage(url: url) { phase in
                    if let loaded = phase.image {
                        loaded.resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(Circle())
        .overlay(Circle().stroke(Theme.border))
    }

    private var initials: String {
        let letters = user.name.split(separator: " ").prefix(2).compactMap(\.first)
        return String(letters).uppercased()
    }
}

private struct ProfileStatsGrid: View {
    let stats: ProfileStats

    var body: some View {
        let items: [(String, String)] = [
            ("Threads", ProfileActivity.compactNumber(stats.threads)),
            ("Longest thread", ProfileActivity.spanLabel(ms: stats.longestThreadMs)),
            ("Longest streak", "\(stats.longestStreakDays)d"),
            ("Current streak", "\(stats.currentStreakDays)d"),
        ]
        LazyVGrid(
            columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
            alignment: .leading, spacing: 28
        ) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.0)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                    Text(item.1)
                        .font(.title3.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.foreground)
                }
            }
        }
    }
}

private struct ProfileSection<Content: View>: View {
    let title: String
    let trailing: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider().overlay(Theme.border)
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
            content
        }
    }
}

private struct ActivityHeatmapView: View {
    let days: [ProfileDay]
    let today: String

    private let cell: CGFloat = 12
    private let gap: CGFloat = 4

    var body: some View {
        let weeks = ProfileActivity.weeks(days: days, today: today)
        let most = max(1, days.map(\.tokens).max() ?? 1)
        ProfileSection(
            title: "Activity",
            trailing: days.isEmpty ? "No activity yet" : "\(ProfileActivity.compactNumber(days.count)) days of work"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top, spacing: gap) {
                                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                                    Text(week.label ?? "")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.mutedForeground)
                                        .fixedSize()
                                        .frame(width: cell, height: 12, alignment: .leading)
                                }
                            }
                            HStack(alignment: .top, spacing: gap) {
                                ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                                    VStack(spacing: gap) {
                                        ForEach(0..<7, id: \.self) { row in
                                            square(week.cells[row], most: most)
                                        }
                                    }
                                    .id(index)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onAppear { proxy.scrollTo(weeks.count - 1, anchor: .trailing) }
                }
                legend
            }
        }
    }

    @ViewBuilder
    private func square(_ cellValue: HeatmapCell?, most: Int) -> some View {
        if let cellValue {
            RoundedRectangle(cornerRadius: 3)
                .fill(Self.fill(level: ProfileActivity.level(tokens: cellValue.tokens, most: most)))
                .frame(width: cell, height: cell)
                .accessibilityLabel("\(ProfileActivity.chartDate(cellValue.date)): \(cellValue.tokens) tokens")
        } else {
            Color.clear.frame(width: cell, height: cell)
        }
    }

    private var legend: some View {
        HStack(spacing: 6) {
            Text("Less")
            ForEach(0..<5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Self.fill(level: level))
                    .frame(width: 10, height: 10)
            }
            Text("More")
        }
        .font(.system(size: 10))
        .foregroundStyle(Theme.mutedForeground)
    }

    private static func fill(level: Int) -> Color {
        switch level {
        case 0: Theme.foreground.opacity(0.08)
        case 1: Theme.chart.opacity(0.20)
        case 2: Theme.chart.opacity(0.40)
        case 3: Theme.chart.opacity(0.65)
        default: Theme.chart
        }
    }
}

private struct TokensChartView: View {
    let days: [ProfileDay]
    let today: String
    let tokens: Int

    var body: some View {
        let series = ProfileActivity.series(days: days, today: today)
        ProfileSection(title: "Tokens", trailing: nil) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(ProfileActivity.compactNumber(tokens))
                        .font(.system(size: 30, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.foreground)
                    Text("tokens")
                        .font(.title3)
                        .foregroundStyle(Theme.mutedForeground)
                }
                if tokens == 0 {
                    Text("Your first thread starts this chart.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .background(Theme.muted.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    VStack(spacing: 8) {
                        TokensAreaChart(values: series.values)
                            .frame(height: 160)
                            .accessibilityLabel("Tokens a day")
                        HStack {
                            Text(ProfileActivity.chartDate(series.dates.first ?? today))
                            Spacer()
                            Text("Today")
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                    }
                }
            }
        }
    }
}

private struct TokensAreaChart: View {
    let values: [Int]

    var body: some View {
        GeometryReader { proxy in
            let points = points(in: proxy.size)
            ZStack {
                Path { path in
                    guard let first = points.first, let last = points.last else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                    path.addLine(to: CGPoint(x: last.x, y: proxy.size.height))
                    path.addLine(to: CGPoint(x: first.x, y: proxy.size.height))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [Theme.chart.opacity(0.35), Theme.chart.opacity(0.02)],
                        startPoint: .top, endPoint: .bottom))
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    points.dropFirst().forEach { path.addLine(to: $0) }
                }
                .stroke(Theme.chart, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let most = Double(max(1, values.max() ?? 1))
        let step = values.count > 1 ? size.width / CGFloat(values.count - 1) : 0
        return values.enumerated().map { index, value in
            CGPoint(
                x: values.count > 1 ? CGFloat(index) * step : size.width / 2,
                y: size.height - CGFloat(Double(value) / most) * size.height)
        }
    }
}
