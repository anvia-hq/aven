import Testing

@testable import AvenIOS

/// The cases of Aven's web `parse-patch.test.ts`, so the two parsers agree.
@Suite("PatchParser")
struct PatchParserTests {
    private let modified = """
        diff --git a/src/a.ts b/src/a.ts
        index 1111111..2222222 100644
        --- a/src/a.ts
        +++ b/src/a.ts
        @@ -1,4 +1,4 @@ function a()
         one
        -two
        +three
         four
        @@ -10 +10,2 @@
        -ten
        +ten!
        +eleven

        """

    @Test func readsHunksWithLineNumbersAndCounts() throws {
        let files = PatchParser.files(in: modified)
        #expect(files.count == 1)
        let file = try #require(files.first)
        #expect(file.path == "src/a.ts")
        #expect(file.status == .modified)
        #expect(file.additions == 3)
        #expect(file.deletions == 2)
        #expect(file.hunks.count == 2)
        #expect(
            file.hunks[0].rows == [
                DiffRow(kind: .ctx, oldNo: 1, newNo: 1, text: "one"),
                DiffRow(kind: .del, oldNo: 2, text: "two"),
                DiffRow(kind: .add, newNo: 2, text: "three"),
                DiffRow(kind: .ctx, oldNo: 3, newNo: 3, text: "four"),
            ])
        #expect(file.hunks[1].rows[2] == DiffRow(kind: .add, newNo: 11, text: "eleven"))
    }

    @Test func tellsAddedDeletedRenamedAndBinaryFilesApart() {
        let files = PatchParser.files(
            in: """
                diff --git a/new.txt b/new.txt
                new file mode 100644
                index 0000000..e69de29
                --- /dev/null
                +++ b/new.txt
                @@ -0,0 +1 @@
                +hi
                diff --git a/gone.txt b/gone.txt
                deleted file mode 100644
                index e69de29..0000000
                --- a/gone.txt
                +++ /dev/null
                @@ -1 +0,0 @@
                -bye
                diff --git a/old.ts b/moved.ts
                similarity index 100%
                rename from old.ts
                rename to moved.ts
                diff --git a/logo.png b/logo.png
                index 1..2 100644
                Binary files a/logo.png and b/logo.png differ

                """)
        #expect(files.map(\.path) == ["new.txt", "gone.txt", "moved.ts", "logo.png"])
        #expect(files.map(\.status) == [.added, .deleted, .renamed, .modified])
        #expect(files.map(\.binary) == [false, false, false, true])
        #expect(files[2].oldPath == "old.ts")
    }

    @Test func aDeletedLineThatLooksLikeAHeaderStaysALine() {
        let files = PatchParser.files(
            in: """
                diff --git a/x.sql b/x.sql
                --- a/x.sql
                +++ b/x.sql
                @@ -1,2 +1,1 @@
                --- comment
                -drop
                \\ No newline at end of file
                +keep
                \\ No newline at end of file

                """)
        #expect(files[0].hunks[0].rows.map(\.text) == ["-- comment", "drop", "keep"])
        #expect(files[0].hunks[0].rows.map(\.kind) == [.del, .del, .add])
    }

    @Test func aPatchCutShortStillGivesTheFilesItHas() {
        let cut = modified.split(separator: "\n", omittingEmptySubsequences: false).prefix(8).joined(separator: "\n")
        #expect(PatchParser.files(in: cut)[0].hunks[0].rows.count == 3)
    }

    @Test func anEmptyPatchHasNoFiles() {
        #expect(PatchParser.files(in: "").isEmpty)
    }

    @Test func keepsPathsContainingSpacesAndBSlash() {
        let files = PatchParser.files(
            in: """
                diff --git a/dir b/file name.ts b/dir b/file name.ts
                index 1111111..2222222 100644
                --- a/dir b/file name.ts
                +++ b/dir b/file name.ts
                @@ -1 +1 @@
                -old
                +new

                """)
        #expect(files.first?.path == "dir b/file name.ts")
        #expect(files.first?.additions == 1)
        #expect(files.first?.deletions == 1)
    }
}

@MainActor
@Suite("Changes")
struct DiffSummaryViewModelTests {
    @Test func loadsTheFilesOfAScope() async {
        let model = DiffSummaryViewModel(sessionId: MockFixtures.SessionID.rateLimiter, service: makeMock(.happy))
        await model.load()
        guard case .loaded(let turn) = model.state else {
            Issue.record("Expected changes, got \(model.state)")
            return
        }
        #expect(turn.files.map(\.path) == ["src/tools/fetch.ts", "src/tools/token-bucket.ts"])
        #expect(turn.files.map(\.status) == [.modified, .added])
        #expect(DiffSummaryViewModel.totals(turn) == "2 files · +18 −1")

        model.scope = .all
        await model.load()
        guard case .loaded(let all) = model.state else { return }
        #expect(all.files.count == 4)
        #expect(all.files.last?.binary == true)
    }

    @Test func noChangesAndAnAwayRunnerAreTheirOwnStates() async {
        let quiet = DiffSummaryViewModel(sessionId: MockFixtures.SessionID.changelog, service: makeMock(.happy))
        await quiet.load()
        guard case .loaded(let none) = quiet.state else {
            Issue.record("Expected an empty diff, got \(quiet.state)")
            return
        }
        #expect(none.files.isEmpty)
        #expect(DiffSummaryViewModel.emptyMessage(for: .turn) == "The latest run didn't change any files.")

        let away = DiffSummaryViewModel(sessionId: MockFixtures.SessionID.stagingDeploy, service: makeMock(.happy))
        await away.load()
        #expect(away.state == .unavailable)

        let offline = DiffSummaryViewModel(sessionId: MockFixtures.SessionID.rateLimiter, service: makeMock(.offline))
        await offline.load()
        #expect(offline.state == .failed(AvenError.hostUnreachable.message))
    }
}

@Suite("DiffLines")
struct DiffLinesTests {
    private func file(lines: Int) -> DiffFile {
        let rows = (1...lines).map { "+line \($0)" }.joined(separator: "\n")
        let patch = "diff --git a/big.txt b/big.txt\n--- /dev/null\n+++ b/big.txt\n@@ -0,0 +1,\(lines) @@\n\(rows)\n"
        return PatchParser.files(in: patch)[0]
    }

    @Test func listsHunkHeadersThenTheirLines() {
        let listing = DiffLines.listing(for: file(lines: 3))
        #expect(listing.hidden == 0)
        #expect(listing.items.count == 4)
        #expect(listing.items[0].kind == .hunk("@@ -0,0 +1,3 @@"))
        #expect(listing.items[3].kind == .row(DiffRow(kind: .add, newNo: 3, text: "line 3")))
    }

    @Test func aLongFileStopsAtTheLimitUntilAllIsAskedFor() {
        let long = file(lines: 2_500)
        let cut = DiffLines.listing(for: long)
        #expect(cut.hidden == 500)
        #expect(cut.items.count == DiffLines.limit + 1)

        let all = DiffLines.listing(for: long, showsAll: true)
        #expect(all.hidden == 0)
        #expect(all.items.count == 2_501)
    }

    @Test func voiceOverSaysWhatHappenedToALine() {
        #expect(DiffLines.spoken(DiffRow(kind: .add, newNo: 12, text: "let a = 1")) == "Line 12 added: let a = 1")
        #expect(DiffLines.spoken(DiffRow(kind: .del, oldNo: 4, text: "")) == "Line 4 removed: empty line")
        #expect(DiffLines.widest(file(lines: 12)) == "@@ -0,0 +1,12 @@".count)
    }
}
