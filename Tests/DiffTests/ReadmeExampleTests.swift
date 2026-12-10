import Testing
import Diff

@Suite("README examples")
struct ReadmeExampleTests {
    /// Every code example in README.md must compile and run against the real
    /// API. This test exercises each one.
    @Test func lineDiffExample() throws {
        let script = try Diff.editScript(
            old: ["a\n", "b\n", "c\n"],
            new: ["a\n", "x\n", "c\n"],
            algorithm: .myers
        )
        #expect(!script.operations.isEmpty)
    }

    @Test func unifiedDiffExample() throws {
        let patch = try Diff.unified(
            old: "line one\nline two\n",
            new: "line one\nline changed\n",
            context: 3,
            algorithm: .myers,
            oldName: "a.txt",
            newName: "b.txt"
        )
        #expect(patch.contains("--- a/a.txt"))
        #expect(patch.contains("+++ b/b.txt"))
        #expect(patch.contains("-line two"))
        #expect(patch.contains("+line changed"))
    }

    @Test func contextDiffExample() throws {
        let ctx = try Diff.context(
            old: "a\nb\nc\n",
            new: "a\nx\nc\n",
            context: 3,
            algorithm: .gnu
        )
        #expect(ctx.contains("*** a"))
        #expect(ctx.contains("--- b"))
        #expect(ctx.contains("! b"))
    }

    @Test func wordDiffExample() throws {
        let wordDiff = try Diff.wordDiff(
            old: "the quick brown fox\n",
            new: "the quick red fox\n",
            format: .plain
        )
        #expect(wordDiff.contains("the quick [-brown-]{+red+} fox"))
    }

    @Test func patchParseAndApplyExample() throws {
        let patchText = """
        --- a/a.txt
        +++ b/a.txt
        @@ -1 +1 @@
        -old line
        +new line
        """
        let patch = try PatchParser.parse(patchText)
        let result = try PatchApplier.apply(patch, to: "old line\n")
        #expect(result == "new line\n")
    }

    @Test func patchReverseExample() throws {
        let patchText = """
        --- a/a.txt
        +++ b/a.txt
        @@ -1 +1 @@
        -old line
        +new line
        """
        let patch = try PatchParser.parse(patchText)
        let reversed = try PatchApplier.reverse(patch)
        let result = try PatchApplier.apply(reversed, to: "new line\n")
        #expect(result == "old line\n")
    }
}