import SwiftUI
import UIKit

struct MarkdownView: View {
    let content: String

    var body: some View {
        let blocks = MarkdownBlockParser.parse(content)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text)
                .font(headingFont(level))
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
                .padding(.top, level <= 2 ? 6 : 4)
                .textSelection(.enabled)
        case .paragraph(let text):
            inlineText(text)
                .font(.body)
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .textSelection(.enabled)
        case .code(let language, let code):
            MarkdownCodeBlock(language: language, code: code)
        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 2)
                inlineText(text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
            }
            .padding(.vertical, 2)
        case .list(let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.marker)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 16, alignment: item.ordered ? .trailing : .center)
                        inlineText(item.text)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(.leading, CGFloat(item.indent) * 14)
                }
            }
        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)
        case .thematicBreak:
            Rectangle()
                .fill(Color.primary.opacity(0.12))
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title3
        case 2: return .headline
        case 3: return .subheadline.weight(.semibold)
        default: return .callout.weight(.semibold)
        }
    }

    private func inlineText(_ source: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: source,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            var styled = attributed
            for run in styled.runs {
                if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                    styled[run.range].font = .system(.callout, design: .monospaced)
                    styled[run.range].backgroundColor = Color.primary.opacity(0.08)
                }
            }
            return Text(styled)
        }
        return Text(source)
    }
}

private struct MarkdownCodeBlock: View {
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((language?.isEmpty == false ? language : "code") ?? "code")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Copied" : "Copy")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.04))

            Divider()
                .overlay(Color.primary.opacity(0.08))

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(12)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        tableCell(header, isHeader: true)
                    }
                }
                .background(Color.primary.opacity(0.05))

                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    Divider()
                        .overlay(Color.primary.opacity(0.10))
                        .gridCellUnsizedAxes([.horizontal])
                    GridRow {
                        ForEach(0..<headers.count, id: \.self) { col in
                            tableCell(col < row.count ? row[col] : "", isHeader: false)
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.10), lineWidth: 1)
        )
    }

    private func tableCell(_ text: String, isHeader: Bool) -> some View {
        let content: Text = {
            if let attributed = try? AttributedString(
                markdown: text,
                options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            ) {
                return Text(attributed)
            }
            return Text(text)
        }()

        return content
            .font(isHeader ? .caption.weight(.medium) : .footnote)
            .foregroundStyle(isHeader ? .secondary : .primary)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }
}

private enum MarkdownBlock {
    struct ListItem {
        let marker: String
        let text: String
        let indent: Int
        let ordered: Bool
    }

    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, code: String)
    case blockquote(String)
    case list([ListItem])
    case table(headers: [String], rows: [[String]])
    case thematicBreak
}

private enum MarkdownBlockParser {
    static func parse(_ input: String) -> [MarkdownBlock] {
        let lines = input.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            if let fence = parseFenceHeader(trimmed) {
                i += 1
                var codeLines: [String] = []
                while i < lines.count {
                    let candidate = lines[i].trimmingCharacters(in: .whitespaces)
                    if candidate.hasPrefix(fence.marker) && candidate.dropFirst(fence.marker.count).allSatisfy({ $0 == "`" || $0 == "~" || $0 == " " }) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(language: fence.language, code: codeLines.joined(separator: "\n")))
                continue
            }

            if isThematicBreak(trimmed) {
                blocks.append(.thematicBreak)
                i += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            if i + 1 < lines.count,
               let headers = parseTableRow(line),
               isTableSeparator(lines[i + 1], columnCount: headers.count) {
                i += 2
                var rows: [[String]] = []
                while i < lines.count, let row = parseTableRow(lines[i]) {
                    rows.append(row)
                    i += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix(">") else { break }
                    let dropped = t.dropFirst().trimmingCharacters(in: .whitespaces)
                    quoteLines.append(dropped)
                    i += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            if parseListItem(line) != nil {
                var items: [MarkdownBlock.ListItem] = []
                while i < lines.count, let item = parseListItem(lines[i]) {
                    items.append(item)
                    i += 1
                }
                blocks.append(.list(items))
                continue
            }

            var paraLines: [String] = []
            while i < lines.count {
                let current = lines[i]
                let t = current.trimmingCharacters(in: .whitespaces)
                if t.isEmpty ||
                    parseFenceHeader(t) != nil ||
                    isThematicBreak(t) ||
                    parseHeading(t) != nil ||
                    t.hasPrefix(">") ||
                    parseListItem(current) != nil {
                    break
                }
                if i + 1 < lines.count,
                   let headers = parseTableRow(current),
                   isTableSeparator(lines[i + 1], columnCount: headers.count) {
                    break
                }
                paraLines.append(current)
                i += 1
            }
            if !paraLines.isEmpty {
                blocks.append(.paragraph(paraLines.joined(separator: "\n")))
            } else {
                i += 1
            }
        }

        return blocks
    }

    private static func parseFenceHeader(_ trimmed: String) -> (marker: String, language: String?)? {
        for char in ["```", "~~~"] {
            if trimmed.hasPrefix(char) {
                let rest = String(trimmed.dropFirst(char.count)).trimmingCharacters(in: .whitespaces)
                let lang = rest.split(separator: " ").first.map(String.init)
                return (char, lang)
            }
        }
        return nil
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" } || stripped.allSatisfy { $0 == "*" } || stripped.allSatisfy { $0 == "_" }
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let after = trimmed.dropFirst(level)
        guard after.first == " " else { return nil }
        return (level, String(after.dropFirst()).trimmingCharacters(in: .whitespaces))
    }

    private static func parseListItem(_ line: String) -> MarkdownBlock.ListItem? {
        let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" }).count
        let indent = leadingSpaces / 2
        let trimmed = String(line.dropFirst(leadingSpaces))

        for bullet in ["- ", "* ", "+ "] {
            if trimmed.hasPrefix(bullet) {
                return MarkdownBlock.ListItem(
                    marker: "•",
                    text: String(trimmed.dropFirst(bullet.count)),
                    indent: indent,
                    ordered: false
                )
            }
        }

        if let dotIndex = trimmed.firstIndex(of: ".") {
            let prefix = trimmed[..<dotIndex]
            let afterDot = trimmed[trimmed.index(after: dotIndex)...]
            if !prefix.isEmpty, prefix.allSatisfy(\.isNumber), afterDot.hasPrefix(" ") {
                return MarkdownBlock.ListItem(
                    marker: "\(prefix).",
                    text: String(afterDot.dropFirst()),
                    indent: indent,
                    ordered: true
                )
            }
        }

        return nil
    }

    private static func parseTableRow(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        var body = trimmed
        if body.hasPrefix("|") { body.removeFirst() }
        if body.hasSuffix("|") { body.removeLast() }
        let cells = body.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.isEmpty ? nil : cells
    }

    private static func isTableSeparator(_ line: String, columnCount: Int) -> Bool {
        guard let cells = parseTableRow(line), cells.count == columnCount else { return false }
        return cells.allSatisfy { cell in
            let cleaned = cell.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            return cleaned.count >= 3 && cleaned.allSatisfy { $0 == "-" }
        }
    }
}
