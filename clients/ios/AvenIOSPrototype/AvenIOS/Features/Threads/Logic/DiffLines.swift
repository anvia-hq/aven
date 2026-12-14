import Foundation

/// A file's diff as one flat list of hunk headers and lines, for a lazy stack: only what is on
/// screen is built (PRD v0.2 F-30). A very long file stops after `limit` lines until the person
/// asks for all of it.
enum DiffLines {
    static let limit = 2_000

    struct Item: Identifiable, Hashable {
        enum Kind: Hashable {
            case hunk(String)
            case row(DiffRow)
        }

        let id: Int
        let kind: Kind
    }

    struct Listing: Hashable {
        var items: [Item]
        /// Lines left out after `limit`; 0 when the whole file is listed.
        var hidden: Int
    }

    static func listing(for file: DiffFile, showsAll: Bool = false) -> Listing {
        var items: [Item] = []
        var shown = 0
        var hidden = 0
        for hunk in file.hunks {
            if !showsAll, shown >= limit {
                hidden += hunk.rows.count
                continue
            }
            items.append(Item(id: items.count, kind: .hunk(hunk.header)))
            for row in hunk.rows {
                if !showsAll, shown >= limit {
                    hidden += 1
                    continue
                }
                items.append(Item(id: items.count, kind: .row(row)))
                shown += 1
            }
        }
        return Listing(items: items, hidden: hidden)
    }

    /// The longest line, in characters, so every row can be as wide as the widest one.
    static func widest(_ file: DiffFile) -> Int {
        file.hunks.reduce(0) { widest, hunk in
            hunk.rows.reduce(max(widest, hunk.header.count)) { max($0, $1.text.count) }
        }
    }

    /// "Line 12 added: …" for VoiceOver; the sign and colour alone are not enough.
    static func spoken(_ row: DiffRow) -> String {
        let text = row.text.isEmpty ? "empty line" : row.text
        switch row.kind {
        case .add: return "Line \(row.newNo ?? 0) added: \(text)"
        case .del: return "Line \(row.oldNo ?? 0) removed: \(text)"
        case .ctx: return "Line \(row.newNo ?? 0): \(text)"
        }
    }
}
