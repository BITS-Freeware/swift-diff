import Testing
import Foundation
@testable import Diff

@Suite("Word diff")
struct WordDiffTests {
    // Each case: a name, the old text, the new text, and the expected
    // output. The expected outputs were produced by git (see the probe
    // in the commit message) and match byte for byte.

    @Test func plainForm() throws {
        // A single-word change inside a line. The header carries the blob
        // hashes, so compare only the body.
        let out = try Diff.wordDiff(
            old: "the quick brown fox\n",
            new: "the quick red fox\n",
            format: .plain
        )
        #expect(out.hasSuffix("the quick [-brown-]{+red+} fox\n"))
    }

    @Test func porcelainForm() throws {
        let out = try Diff.wordDiff(
            old: "the quick brown fox\n",
            new: "the quick red fox\n",
            format: .porcelain
        )
        #expect(out.contains(" the quick \n-brown\n+red\n  fox\n~\n"))
    }

    @Test func wholeLineSubstitution() throws {
        // No shared words: the pair prints as one block.
        let out = try Diff.wordDiff(
            old: "alpha beta\n",
            new: "gamma delta\n",
            format: .plain
        )
        #expect(out.contains("[-alpha beta-]{+gamma delta+}\n"))
    }

    @Test func pureInsertion() throws {
        let out = try Diff.wordDiff(
            old: "keep line\n",
            new: "keep line\nbrand new line\n",
            format: .plain
        )
        #expect(out.contains("{+brand new line+}\n"))
    }

    @Test func pureDeletion() throws {
        let out = try Diff.wordDiff(
            old: "alpha beta\ngamma delta\nkeep line\n",
            new: "keep line\n",
            format: .plain
        )
        #expect(out.contains("[-alpha beta-]\n[-gamma delta-]\n"))
        #expect(out.contains("keep line\n"))
    }

    @Test func identicalTextIsEmpty() throws {
        #expect(try Diff.wordDiff(old: "same\nsame\n", new: "same\nsame\n",
                                  format: .plain) == "")
        #expect(try Diff.wordDiff(old: "same\nsame\n", new: "same\nsame\n",
                                  format: .porcelain) == "")
    }

    @Test func whitespaceOnlyChangeIsUnmarked() throws {
        // Only whitespace runs differ: git prints the new text with no
        // markers.
        let out = try Diff.wordDiff(old: "a b\n", new: "a  b\n",
                                    format: .plain)
        #expect(out.contains("a  b\n"))
        #expect(!out.contains("[-"))
        #expect(!out.contains("{+"))
    }

    @Test func noTrailingNewline() throws {
        let out = try Diff.wordDiff(
            old: "no trailing newline",
            new: "no trailing newline!\nsecond\n",
            format: .plain
        )
        #expect(out.contains("no trailing [-newline-]{+newline!+}\n"))
        #expect(out.contains("{+second+}\n"))
    }

    @Test func crlfIsPreserved() throws {
        let out = try Diff.wordDiff(
            old: "a b\r\nc d\r\n",
            new: "a X\r\nc Y\r\n",
            format: .plain
        )
        #expect(out.contains("a [-b-]{+X+}\r\n"))
        #expect(out.contains("c [-d-]{+Y+}\r\n"))
    }

    @Test func characterUnit() throws {
        // The character unit diffs individual scalars.
        let out = try Diff.wordDiff(
            old: "hello\n",
            new: "hallo\n",
            format: .plain,
            unit: .characters
        )
        #expect(out.contains("h[-e-]{+a+}llo\n"))
    }

    @Test func wordTokenizerSplitsRuns() {
        let t = WordTokenizer()
        #expect(t.tokenize("a b") == ["a", " ", "b"])
        #expect(t.tokenize("a  b") == ["a", "  ", "b"])
        #expect(t.tokenize("") == [])
        #expect(WordTokenizer.characters("ab") == ["a", "b"])
    }
}