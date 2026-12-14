import Foundation

/// Splits a unified git patch into files, hunks and numbered rows: a port of Aven's web
/// `modules/diff/parse-patch.ts`, with its tests. A patch cut short still gives what it has.
enum PatchParser {
    static func files(in patch: String) -> [DiffFile] {
        var state = State()
        for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
            state.read(String(line))
        }
        return state.files
    }

    /// Where the parser is: the files so far and the open hunk's remaining lines.
    private struct State {
        var files: [DiffFile] = []
        var hasHunk = false
        var oldLeft = 0
        var newLeft = 0
        var oldNo = 0
        var newNo = 0

        mutating func read(_ line: String) {
            if hasHunk, oldLeft > 0 || newLeft > 0, !files.isEmpty {
                if let row = PatchParser.row(of: line, oldNo: oldNo, newNo: newNo) {
                    add(row)
                    return
                }
                if line.hasPrefix("\\") { return }
            }
            if let path = PatchParser.headerPath(line) {
                hasHunk = false
                files.append(DiffFile(path: path, status: .modified, binary: false, additions: 0, deletions: 0, hunks: []))
                return
            }
            guard !files.isEmpty else { return }
            if let opening = PatchParser.hunkHeader(line) {
                oldNo = opening.oldStart
                oldLeft = opening.oldCount
                newNo = opening.newStart
                newLeft = opening.newCount
                files[files.count - 1].hunks.append(DiffHunk(header: line, rows: []))
                hasHunk = true
            } else {
                PatchParser.applyHeader(line, to: &files[files.count - 1])
            }
        }

        private mutating func add(_ row: DiffRow) {
            let last = files.count - 1
            files[last].hunks[files[last].hunks.count - 1].rows.append(row)
            if row.kind != .add {
                oldLeft -= 1
                oldNo += 1
            }
            if row.kind != .del {
                newLeft -= 1
                newNo += 1
            }
            if row.kind == .add { files[last].additions += 1 }
            if row.kind == .del { files[last].deletions += 1 }
        }
    }

    /// The lines between `diff --git` and the first hunk: path, status, binary.
    private static func applyHeader(_ line: String, to file: inout DiffFile) {
        if line.hasPrefix("+++ b/") {
            file.path = String(line.dropFirst("+++ b/".count))
        } else if line.hasPrefix("new file mode") {
            file.status = .added
        } else if line.hasPrefix("deleted file mode") {
            file.status = .deleted
        } else if line.hasPrefix("rename from ") {
            file.status = .renamed
            file.oldPath = String(line.dropFirst("rename from ".count))
        } else if line.hasPrefix("rename to ") {
            file.path = String(line.dropFirst("rename to ".count))
        } else if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
            file.binary = true
        }
    }

    /// The path from `diff --git a/<p> b/<p>`, keeping paths that contain " b/" intact.
    static func headerPath(_ line: String) -> String? {
        guard line.hasPrefix("diff --git a/") else { return nil }
        let rest = Array(line.dropFirst("diff --git ".count))
        let doubled = rest.count - 5
        if doubled > 0, doubled % 2 == 0 {
            let mid = doubled / 2
            let left = String(rest[2..<(2 + mid)])
            let separator = String(rest[(2 + mid)..<(5 + mid)])
            let right = String(rest[(5 + mid)...])
            if separator == " b/", left == right { return left }
        }
        guard let range = line.range(of: " b/", options: .backwards) else { return nil }
        return String(line[range.upperBound...])
    }

    private struct HunkStart {
        let oldStart: Int
        let oldCount: Int
        let newStart: Int
        let newCount: Int
    }

    /// `@@ -a,b +c,d @@`: where each side starts and how many lines (a count defaults to 1).
    private static func hunkHeader(_ line: String) -> HunkStart? {
        guard line.hasPrefix("@@ -"), let end = line.range(of: " @@", range: line.index(line.startIndex, offsetBy: 3)..<line.endIndex)
        else { return nil }
        let ranges = line[line.index(line.startIndex, offsetBy: 4)..<end.lowerBound].split(separator: " +")
        guard ranges.count == 2, let old = numbers(ranges[0]), let new = numbers(ranges[1]) else { return nil }
        return HunkStart(oldStart: old.start, oldCount: old.count, newStart: new.start, newCount: new.count)
    }

    private static func numbers(_ text: Substring) -> (start: Int, count: Int)? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard let start = Int(parts[0]) else { return nil }
        guard parts.count > 1 else { return (start, 1) }
        guard let count = Int(parts[1]) else { return nil }
        return (start, count)
    }

    private static func row(of line: String, oldNo: Int, newNo: Int) -> DiffRow? {
        let text = String(line.dropFirst())
        switch line.first {
        case "+": return DiffRow(kind: .add, newNo: newNo, text: text)
        case "-": return DiffRow(kind: .del, oldNo: oldNo, text: text)
        case " ": return DiffRow(kind: .ctx, oldNo: oldNo, newNo: newNo, text: text)
        default: return line.isEmpty ? DiffRow(kind: .ctx, oldNo: oldNo, newNo: newNo, text: "") : nil
        }
    }
}
