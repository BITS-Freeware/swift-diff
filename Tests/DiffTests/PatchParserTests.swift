import Testing
import Foundation
@testable import Diff

// Unit tests for the unified and context patch parser (M4).
@Suite("Patch parser")
struct PatchParserTests {

    // MARK: - Unified

    @Test func parseSimpleUnifiedHunk() throws {
        let text = """
        --- a/file.txt
        +++ b/file.txt
        @@ -1,3 +1,4 @@
         line1
        -old
        +new
        +added
         line3
        """
        let patch = try PatchParser.parse(text)
        #expect(!patch.isContext)
        #expect(patch.files.count == 1)
        let f = patch.files[0]
        #expect(f.oldName == "file.txt")
        #expect(f.newName == "file.txt")
        #expect(f.hunks.count == 1)
        let h = f.hunks[0]
        #expect(h.oldStart == 1)
        #expect(h.oldCount == 3)
        #expect(h.newStart == 1)
        #expect(h.newCount == 4)
        // Body: context, deletion, insertion, insertion, context.
        #expect(h.lines.count == 5)
        #expect(h.lines[0].kind == .context)
        #expect(h.lines[0].content == "line1")
        #expect(h.lines[1].kind == .deletion)
        #expect(h.lines[1].content == "old")
        #expect(h.lines[2].kind == .insertion)
        #expect(h.lines[2].content == "new")
        #expect(h.lines[3].kind == .insertion)
        #expect(h.lines[3].content == "added")
        #expect(h.lines[4].kind == .context)
        #expect(h.lines[4].content == "line3")
    }

    @Test func parseGitExtendedHeaders() throws {
        let text = """
        diff --git a/src/main.swift b/src/main.swift
        index 1111111..2222222 100644
        --- a/src/main.swift
        +++ b/src/main.swift
        @@ -1,2 +1,2 @@
        -old
        +new
         keep
        """
        let patch = try PatchParser.parse(text)
        let f = patch.files[0]
        #expect(f.oldName == "src/main.swift")
        #expect(f.newName == "src/main.swift")
        #expect(f.oldHash == "1111111")
        #expect(f.newHash == "2222222")
        #expect(!f.isNew)
        #expect(!f.isDelete)
        #expect(!f.isRename)
    }

    @Test func parseNewFile() throws {
        let text = """
        diff --git a/new.txt b/new.txt
        new file mode 100644
        index 0000000..3333333
        --- /dev/null
        +++ b/new.txt
        @@ -0,0 +1,2 @@
        +a
        +b
        """
        let patch = try PatchParser.parse(text)
        let f = patch.files[0]
        #expect(f.isNew)
        #expect(f.newMode == "100644")
        #expect(f.newName == "new.txt")
        #expect(f.hunks.count == 1)
        let h = f.hunks[0]
        #expect(h.oldStart == 0)
        #expect(h.oldCount == 0)
        #expect(h.newStart == 1)
        #expect(h.newCount == 2)
        #expect(h.lines.count == 2)
        #expect(h.lines[0].kind == .insertion)
        #expect(h.lines[1].kind == .insertion)
    }

    @Test func parseDeletedFile() throws {
        let text = """
        diff --git a/gone.txt b/gone.txt
        deleted file mode 100644
        index 4444444..0000000
        --- a/gone.txt
        +++ /dev/null
        @@ -1,2 +0,0 @@
        -a
        -b
        """
        let patch = try PatchParser.parse(text)
        let f = patch.files[0]
        #expect(f.isDelete)
        #expect(f.oldMode == "100644")
        #expect(f.oldName == "gone.txt")
        #expect(f.hunks[0].lines.count == 2)
        #expect(f.hunks[0].lines[0].kind == .deletion)
    }

    @Test func parseRename() throws {
        let text = """
        diff --git a/old.txt b/new.txt
        rename from old.txt
        rename to new.txt
        similarity index 100%
        """
        let patch = try PatchParser.parse(text)
        let f = patch.files[0]
        #expect(f.isRename)
        #expect(f.renameFrom == "old.txt")
        #expect(f.renameTo == "new.txt")
    }

    @Test func parseMultipleHunks() throws {
        let text = """
        --- a/f
        +++ b/f
        @@ -1,2 +1,2 @@
        -a
        +A
         b
        @@ -5,2 +5,2 @@
        -e
        +E
         f
        """
        let patch = try PatchParser.parse(text)
        #expect(patch.files[0].hunks.count == 2)
        #expect(patch.files[0].hunks[0].oldStart == 1)
        #expect(patch.files[0].hunks[1].oldStart == 5)
    }

    @Test func parseNoNewlineMarker() throws {
        // The `\ No newline at end of file` marker clears the terminator of
        // the preceding line.
        let text = """
        --- a/f
        +++ b/f
        @@ -1 +1 @@
        -old
        \\ No newline at end of file
        +new
        \\ No newline at end of file
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.lines.count == 2)
        #expect(h.lines[0].terminator == "")
        #expect(h.lines[1].terminator == "")
    }

    @Test func parseCRLF() throws {
        let text = "--- a/f\r\n+++ b/f\r\n@@ -1 +1 @@\r\n-old\r\n+new\r\n"
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.lines.count == 2)
        #expect(h.lines[0].terminator == "\r\n")
        #expect(h.lines[1].terminator == "\r\n")
    }

    @Test func parseCountDefaultsToOne() throws {
        // `@@ -1 +1 @@` (no count) means one line on each side.
        let text = """
        --- a/f
        +++ b/f
        @@ -1 +1 @@
        -x
        +y
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.oldCount == 1)
        #expect(h.newCount == 1)
    }

    @Test func parseHunkHeadingAfterSecondAt() throws {
        // A section heading after the second `@@` is ignored.
        let text = """
        --- a/f
        +++ b/f
        @@ -1,1 +1,1 @@ func foo()
        -a
        +b
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.oldStart == 1)
        #expect(h.oldCount == 1)
        #expect(h.newCount == 1)
        #expect(h.lines.count == 2)
    }

    // MARK: - Context

    @Test func parseSimpleContextHunk() throws {
        let text = """
        *** a/file.txt	2026-01-01 00:00:00.000000000 +0000
        --- b/file.txt	2026-01-01 00:00:00.000000000 +0000
        ***************
        *** 1,3 ****
          line1
        - old
          line3
        --- 1,3 ----
          line1
        + new
          line3
        """
        let patch = try PatchParser.parse(text)
        #expect(patch.isContext)
        #expect(patch.files.count == 1)
        let f = patch.files[0]
        #expect(f.oldName == "file.txt")
        #expect(f.newName == "file.txt")
        #expect(f.hunks.count == 1)
        let h = f.hunks[0]
        #expect(h.oldStart == 1)
        #expect(h.oldCount == 3)
        #expect(h.newStart == 1)
        #expect(h.newCount == 3)
        // Body: context, deletion, insertion, context.
        #expect(h.lines.count == 4)
        #expect(h.lines[0].kind == .context)
        #expect(h.lines[0].content == "line1")
        #expect(h.lines[1].kind == .deletion)
        #expect(h.lines[1].content == "old")
        #expect(h.lines[2].kind == .insertion)
        #expect(h.lines[2].content == "new")
        #expect(h.lines[3].kind == .context)
        #expect(h.lines[3].content == "line3")
    }

    @Test func parseContextSubstitution() throws {
        // A changed line appears as `!` in both blocks: a substitution.
        let text = """
        *** a/f
        --- b/f
        ***************
        *** 1,2 ****
        ! old
          keep
        --- 1,2 ----
        ! new
          keep
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.lines.count == 3)
        #expect(h.lines[0].kind == .deletion)
        #expect(h.lines[0].content == "old")
        #expect(h.lines[1].kind == .insertion)
        #expect(h.lines[1].content == "new")
        #expect(h.lines[2].kind == .context)
        #expect(h.lines[2].content == "keep")
    }

    @Test func parseContextPureInsertion() throws {
        // A line present only in the new block is a pure insertion.
        let text = """
        *** a/f
        --- b/f
        ***************
        *** 1 ****
          a
        --- 1,2 ----
          a
        + b
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.lines.count == 2)
        #expect(h.lines[0].kind == .context)
        #expect(h.lines[0].content == "a")
        #expect(h.lines[1].kind == .insertion)
        #expect(h.lines[1].content == "b")
    }

    @Test func parseContextPureDeletion() throws {
        // A line present only in the old block is a pure deletion.
        let text = """
        *** a/f
        --- b/f
        ***************
        *** 1,2 ****
          a
        - b
        --- 1 ----
          a
        """
        let patch = try PatchParser.parse(text)
        let h = patch.files[0].hunks[0]
        #expect(h.lines.count == 2)
        #expect(h.lines[0].kind == .context)
        #expect(h.lines[0].content == "a")
        #expect(h.lines[1].kind == .deletion)
        #expect(h.lines[1].content == "b")
    }
    // MARK: - Malformed

    @Test func malformedNoFileHeaders() {
        #expect(throws: PatchError.self) {
            try PatchParser.parse("no headers here\n")
        }
    }

    @Test func malformedHunkCountsMismatch() {
        // Header says 3 lines but the body has 2.
        let text = """
        --- a/f
        +++ b/f
        @@ -1,3 +1,3 @@
        -a
        +b
        """
        #expect(throws: PatchError.self) {
            try PatchParser.parse(text)
        }
    }

    @Test func malformedUnexpectedBodyLine() {
        // A body line with no marker.
        let text = """
        --- a/f
        +++ b/f
        @@ -1,1 +1,1 @@
        -a
        b
        """
        #expect(throws: PatchError.self) {
            try PatchParser.parse(text)
        }
    }

    @Test func malformedBadRange() {
        let text = """
        --- a/f
        +++ b/f
        @@ -x,1 +1,1 @@
        -a
        +b
        """
        #expect(throws: PatchError.self) {
            try PatchParser.parse(text)
        }
    }

    // MARK: - Round trip (parse a real git diff)

    @Test func parseRealGitDiff() throws {
        // A realistic git diff with a section heading and multiple hunks.
        // A blank context line is a single space (git's representation).
        let lines = [
            "diff --git a/example.swift b/example.swift",
            "index abc1234..def5678 100644",
            "--- a/example.swift",
            "+++ b/example.swift",
            "@@ -1,6 +1,7 @@",
            " func foo() {",
            "-    let x = 1",
            "+    let x = 2",
            "+    let y = 3",
            "     print(x)",
            " }",
            " ",
            " func bar() {",
            "@@ -10,2 +11,2 @@ func bar() {",
            "-    let z = 9",
            "+    let z = 10",
            "     return z",
        ]
        let text = lines.joined(separator: "\n") + "\n"
        let patch = try PatchParser.parse(text)
        #expect(patch.files.count == 1)
        let f = patch.files[0]
        #expect(f.oldName == "example.swift")
        #expect(f.newName == "example.swift")
        #expect(f.oldHash == "abc1234")
        #expect(f.newHash == "def5678")
        #expect(f.hunks.count == 2)
        #expect(f.hunks[0].oldStart == 1)
        #expect(f.hunks[0].oldCount == 6)
        #expect(f.hunks[0].newStart == 1)
        #expect(f.hunks[0].newCount == 7)
        #expect(f.hunks[1].oldStart == 10)
        #expect(f.hunks[1].newStart == 11)
    }
}
