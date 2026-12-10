import Testing
import Foundation
@testable import Diff

/// Unit tests for the indent measure and the split score (spec section 6),
/// built from the spec's rules and the worked example. The worked example
/// (`repeated-lines`) has every line at indent 0 with no blanks, so every
/// split there scores (0, 0) — covered by `workedExampleScoresAreZero`.
@Suite("Compaction unit tests")
struct CompactionUnitTests {

    // MARK: Indent

    @Test func indentOfPlainLines() {
        #expect(Compaction.indent(of: "abc\n") == 0)
        #expect(Compaction.indent(of: "  abc\n") == 2)
        #expect(Compaction.indent(of: "abc") == 0) // no newline
    }

    @Test func indentTabsAdvanceToNextMultipleOfEight() {
        #expect(Compaction.indent(of: "\tabc\n") == 8)
        #expect(Compaction.indent(of: "\t\tabc\n") == 16)
        #expect(Compaction.indent(of: " \tabc\n") == 8)
        #expect(Compaction.indent(of: "\t abc\n") == 9)
    }

    @Test func indentOtherWhitespaceCountsZero() {
        #expect(Compaction.indent(of: "\u{0B}abc\n") == 0)
        #expect(Compaction.indent(of: "\u{0C}abc\n") == 0)
        #expect(Compaction.indent(of: " \r abc\n") == 2)
        #expect(Compaction.indent(of: "\t\r\tabc\n") == 16)
    }

    @Test func indentBlankLinesAreMinusOne() {
        #expect(Compaction.indent(of: "") == -1)
        #expect(Compaction.indent(of: "\n") == -1)
        #expect(Compaction.indent(of: "   \n") == -1)
        #expect(Compaction.indent(of: "\t \n") == -1)
        #expect(Compaction.indent(of: "\r\n") == -1)
        #expect(Compaction.indent(of: "\r") == -1)
    }

    @Test func indentStopsAtFirstNonWhitespace() {
        #expect(Compaction.indent(of: "x\t \n") == 0)
        #expect(Compaction.indent(of: "  x  y\n") == 2)
    }

    @Test func indentIsCappedAt200() {
        #expect(Compaction.indent(of: String(repeating: " ", count: 200) + "x") == 200)
        #expect(Compaction.indent(of: String(repeating: " ", count: 250) + "x") == 200)
        #expect(Compaction.indent(of: String(repeating: "\t", count: 30) + "x") == 200)
    }

    // MARK: Split score

    /// Hand-computed per spec §6: split before line 1 of `a\n b\n`.
    /// indent 0; pre: 0 blanks, preIndent 0; post: 0 blanks, postIndent −1.
    /// No start-of-file or end-of-file penalties; totalBlank 0; ind 0 ==
    /// preIndent 0 → nothing more. Score (0, 0).
    @Test func splitScoreMiddleOfFile() {
        let lines = ["a\n", "b\n"]
        #expect(Compaction.splitScore(lines: lines, t: 1)
                == Compaction.SplitScore(indentSum: 0, penalty: 0))
    }

    /// Split at the end of a one-line file: indent −1, endOfFile +21,
    /// postBlankAll 1, totalBlank 1 → −30 + 6; ind = postIndent = −1.
    /// Score (−1, −3).
    @Test func splitScoreEndOfFile() {
        let lines = ["a\n"]
        #expect(Compaction.splitScore(lines: lines, t: 1)
                == Compaction.SplitScore(indentSum: -1, penalty: -3))
    }

    /// One blank line before: totalBlank 1 → −30; ind 0 == preIndent 0.
    /// Score (0, −30).
    @Test func splitScoreBlankLineBefore() {
        let lines = ["a\n", "\n", "b\n"]
        #expect(Compaction.splitScore(lines: lines, t: 2)
                == Compaction.SplitScore(indentSum: 0, penalty: -30))
    }

    /// Indent grows (0 → 4) with no blanks: penalty −4. Score (4, −4).
    @Test func splitScoreIndentGrows() {
        let lines = ["a\n", "    b\n"]
        #expect(Compaction.splitScore(lines: lines, t: 1)
                == Compaction.SplitScore(indentSum: 4, penalty: -4))
    }

    /// Indent shrinks (4 → 0) and the next line is deeper (4 > 0), no
    /// blanks: penalty 24. Score (0, 24).
    @Test func splitScoreIndentShrinksPostDeeper() {
        let lines = ["    a\n", "b\n", "    c\n"]
        #expect(Compaction.splitScore(lines: lines, t: 1)
                == Compaction.SplitScore(indentSum: 0, penalty: 24))
    }

    /// Indent shrinks (4 → 0) at the end of the file, no blanks: penalty 23.
    /// Score (0, 23).
    @Test func splitScoreIndentShrinksAtEnd() {
        let lines = ["    a\n", "b\n"]
        #expect(Compaction.splitScore(lines: lines, t: 1)
                == Compaction.SplitScore(indentSum: 0, penalty: 23))
    }

    /// Split before the first line: start-of-file penalty +1. Score (0, 1).
    @Test func splitScoreStartOfFile() {
        let lines = ["a\n"]
        #expect(Compaction.splitScore(lines: lines, t: 0)
                == Compaction.SplitScore(indentSum: 0, penalty: 1))
    }

    /// Twenty blank lines before: the walk stops with preIndent 0;
    /// totalBlank 20 → −600; ind 0 == preIndent 0. Score (0, −600).
    @Test func splitScoreTwentyBlanksBefore() {
        var lines = ["a\n"]
        for _ in 0..<20 { lines.append("\n") }
        lines.append("b\n")
        #expect(Compaction.splitScore(lines: lines, t: 21)
                == Compaction.SplitScore(indentSum: 0, penalty: -600))
    }

    /// All-blank one-line file, split before line 0: start-of-file +1,
    /// indent −1 so postBlankAll 1, totalBlank 1 → −30 + 6; ind = −1.
    /// Score (−1, −23).
    @Test func splitScoreAllBlankFile() {
        let lines = ["\n"]
        #expect(Compaction.splitScore(lines: lines, t: 0)
                == Compaction.SplitScore(indentSum: -1, penalty: -23))
    }

    /// The worked example: every line at indent 0, no blanks, so every
    /// split in the middle of the file scores (0, 0) and the "less than or
    /// equal" rule keeps the last candidate.
    @Test func workedExampleScoresAreZero() {
        let lines = ["x\n", "y\n", "x\n", "y\n", "x\n", "y\n", "x\n", "y\n", "x"]
        for t in 0..<lines.count {
            let s = Compaction.splitScore(lines: lines, t: t)
            if t > 0 && t < lines.count - 1 {
                #expect(s == Compaction.SplitScore(indentSum: 0, penalty: 0),
                        "t=\(t) scored \(s)")
            }
        }
    }

    // MARK: Comparing scores

    @Test func compareScores() {
        let a = Compaction.SplitScore(indentSum: 0, penalty: 0)
        #expect(Compaction.compare(a, a) == 0)
        #expect(Compaction.compare(Compaction.SplitScore(indentSum: 1, penalty: 0), a) == 60)
        #expect(Compaction.compare(a, Compaction.SplitScore(indentSum: 1, penalty: 0)) == -60)
        #expect(Compaction.compare(Compaction.SplitScore(indentSum: 0, penalty: 5), a) == 5)
        #expect(Compaction.compare(Compaction.SplitScore(indentSum: 0, penalty: -5), a) == -5)
        // Indent sum dominates: a worse penalty can't beat a better indent.
        #expect(Compaction.compare(Compaction.SplitScore(indentSum: 1, penalty: 100),
                                   Compaction.SplitScore(indentSum: 0, penalty: -100)) > 0)
    }
}
