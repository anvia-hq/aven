import SwiftUI

/// One file's changes as a unified diff, read-only (PRD v0.2 F-30): old and new line numbers,
/// added and removed lines marked with `+` and `−` as well as colour, hunk headers, and sideways
/// scrolling for long lines. Built lazily; a file longer than 2,000 lines shows the first part and
/// a Show all button.
struct FileDiffView: View {
    let file: DiffFile

    @State private var showsAll = false
    @ScaledMetric(relativeTo: .caption) private var charWidth: CGFloat = 7.3
    @ScaledMetric(relativeTo: .caption) private var numberWidth: CGFloat = 34

    private var listing: DiffLines.Listing { DiffLines.listing(for: file, showsAll: showsAll) }

    var body: some View {
        content
            .background(Color.aven.background)
            .navigationTitle((file.path as NSString).lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("fileDiff")
    }

    @ViewBuilder
    private var content: some View {
        if file.binary {
            StateView(title: "Binary file", systemImage: "doc", message: Text("This file's changes can't be shown as text."))
        } else if file.hunks.isEmpty {
            StateView(
                title: file.status == .renamed ? "Renamed" : "No line changes",
                systemImage: file.status == .renamed ? "arrow.right.square" : "doc",
                message: Text(file.oldPath.map { "Moved from \($0) without changing its lines." } ?? "Only the file's mode changed.")
            )
        } else {
            lines
        }
    }

    private var lines: some View {
        let listing = listing
        // Every row as wide as the longest line, so the colours run edge to edge while scrolling.
        let width = CGFloat(DiffLines.widest(file) + 2) * charWidth + numberWidth * 2
        return GeometryReader { proxy in
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(listing.items) { item in
                        DiffLineRow(item: item, numberWidth: numberWidth, width: max(width, proxy.size.width))
                    }
                    if listing.hidden > 0 {
                        Button("Show all \(listing.hidden) more lines") { showsAll = true }
                            .font(Font.aven.button)
                            .padding(AvenSpacing.sm)
                            .frame(minHeight: AvenSpacing.minTapTarget)
                            .accessibilityIdentifier("fileDiffShowAll")
                    }
                }
            }
        }
    }
}

/// A hunk header or one line: old and new numbers, a `+`/`−` mark, then the text.
private struct DiffLineRow: View {
    let item: DiffLines.Item
    let numberWidth: CGFloat
    /// Every row is this wide, so its colour runs edge to edge.
    let width: CGFloat

    var body: some View {
        switch item.kind {
        case .hunk(let header):
            Text(header)
                .font(Font.aven.code)
                .foregroundStyle(Color.aven.info)
                .padding(.horizontal, AvenSpacing.xs)
                .padding(.vertical, 6)
                .frame(minWidth: width, alignment: .leading)
                .background(Color.aven.runningFill)
                .accessibilityLabel("Changes at \(header)")
        case .row(let row):
            HStack(spacing: 0) {
                number(row.oldNo)
                number(row.newNo)
                Text(sign(row.kind))
                    .frame(width: 16)
                    .foregroundStyle(tint(row.kind))
                Text(row.text.isEmpty ? " " : row.text)
                    .foregroundStyle(Color.aven.foreground)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .font(Font.aven.code)
            .padding(.vertical, 1)
            .frame(minWidth: width, alignment: .leading)
            .background(fill(row.kind))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(DiffLines.spoken(row))
        }
    }

    private func number(_ value: Int?) -> some View {
        Text(value.map(String.init) ?? "")
            .foregroundStyle(Color.aven.mutedForeground)
            .frame(width: numberWidth, alignment: .trailing)
            .padding(.trailing, 4)
    }

    private func sign(_ kind: DiffRow.Kind) -> String {
        switch kind {
        case .add: "+"
        case .del: "−"
        case .ctx: " "
        }
    }

    private func tint(_ kind: DiffRow.Kind) -> Color {
        switch kind {
        case .add: Color.aven.success
        case .del: Color.aven.destructive
        case .ctx: Color.aven.mutedForeground
        }
    }

    private func fill(_ kind: DiffRow.Kind) -> Color {
        switch kind {
        case .add: Color.aven.doneFill
        case .del: Color.aven.failedFill
        case .ctx: .clear
        }
    }
}

#if DEBUG
#Preview("Changed file") {
    NavigationStack {
        FileDiffView(file: PatchParser.files(in: MockDiffs.patch(for: MockFixtures.SessionID.rateLimiter, scope: .turn))[0])
    }
    .previewChrome()
}

#Preview("Large file") {
    let rows = (1...3_000).map { "+line \($0) of a long generated file, with some width to scroll sideways through" }
    let patch =
        "diff --git a/big.txt b/big.txt\nnew file mode 100644\n--- /dev/null\n+++ b/big.txt\n@@ -0,0 +1,3000 @@\n"
        + rows.joined(separator: "\n")
    return NavigationStack {
        FileDiffView(file: PatchParser.files(in: patch)[0])
    }
    .previewChrome()
}

#Preview("Binary") {
    NavigationStack {
        FileDiffView(file: DiffFile(path: "assets/logo.png", status: .modified, binary: true, additions: 0, deletions: 0, hunks: []))
    }
    .previewChrome()
}
#endif
