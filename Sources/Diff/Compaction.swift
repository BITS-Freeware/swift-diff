// Compaction pass (spec section 6): after any of the three algorithms, git
// slides each change group to where it "belongs", so the diff lines up the
// way a human expects. This file implements that pass over the changed-line
// flags, written from the behavior spec (docs/spec/git-diff-behavior.md §6);
// not a port of git's code (decision 0001).
//
// It runs twice: first over the old file's flags (the new file is "the other
// file"), then over the new file's flags (the old file is the other file).
//
// STATUS: substep 2 — the indent measure and the split score (spec §6) are
// implemented and unit-tested. The group walk and the slide machinery land
// in substep 3; `run` is still a no-op.

import Foundation

enum Compaction {

    /// Slide the change groups of both files into place, in place.
    ///
    /// `changed1`/`changed2` are the changed-line flags for `old`/`new`
    /// (index `i` true means line `i` is deleted/inserted). On return they
    /// hold the compacted flags.
    static func run(old: [String], new: [String],
                    changed1: inout [Bool],
                    changed2: inout [Bool]) {
        // No-op placeholder (substeps 1-2). The real pass: compactPass over
        // the old file's flags, then over the new file's flags.
        _ = old; _ = new; _ = changed1; _ = changed2
    }

    // MARK: Indent of a line (spec §6)

    /// The indent of one line: leading spaces count 1, tabs advance to the
    /// next multiple of 8, other whitespace (CR, vertical tab, form feed)
    /// counts 0; stop at the first non-whitespace byte. A line that is all
    /// whitespace (including its newline) is blank and has no indent (−1).
    /// The indent is capped at 200.
    static func indent(of line: String) -> Int {
        var indent = 0
        var sawNonBlank = false
        for scalar in line.unicodeScalars {
            switch scalar.value {
            case 0x20: // space
                indent += 1
            case 0x09: // tab
                indent = (indent / 8 + 1) * 8
            case 0x0D, 0x0B, 0x0C, 0x0A: // CR, vertical tab, form feed, LF
                break
            default:
                sawNonBlank = true
                break
            }
            if sawNonBlank { break }
        }
        if !sawNonBlank { return -1 }
        return min(indent, 200)
    }

    // MARK: Split score (spec §6)

    /// A split score: the two totals the spec's comparison works on.
    struct SplitScore: Equatable {
        var indentSum: Int
        var penalty: Int
    }

    /// Measure the split before line `t` of `lines` (spec §6): the indent at
    /// `t`, and the blank/indent walks up and down from `t`.
    static func splitMeasure(lines: [String], t: Int)
        -> (indent: Int, preBlank: Int, preIndent: Int,
            postBlank: Int, postIndent: Int) {
        let atT = t >= lines.count ? -1 : indent(of: lines[t])
        var preBlank = 0
        var preIndent: Int? = nil
        var i = t - 1
        while i >= 0 {
            let ind = indent(of: lines[i])
            if ind == -1 {
                preBlank += 1
                if preBlank == 20 { preIndent = 0; break }
            } else {
                preIndent = ind
                break
            }
            i -= 1
        }
        if preIndent == nil { preIndent = -1 }
        var postBlank = 0
        var postIndent: Int? = nil
        i = t + 1
        while i < lines.count {
            let ind = indent(of: lines[i])
            if ind == -1 {
                postBlank += 1
                if postBlank == 20 { postIndent = 0; break }
            } else {
                postIndent = ind
                break
            }
            i += 1
        }
        if postIndent == nil { postIndent = -1 }
        return (atT, preBlank, preIndent!, postBlank, postIndent!)
    }

    /// Score the split before line `t` of `lines` (spec §6).
    static func splitScore(lines: [String], t: Int) -> SplitScore {
        let m = splitMeasure(lines: lines, t: t)
        let endOfFile = t >= lines.count
        var penalty = 0
        var indentSum = 0
        if m.preIndent == -1 && m.preBlank == 0 { penalty += 1 }
        if endOfFile { penalty += 21 }
        let postBlankAll = m.indent == -1 ? 1 + m.postBlank : 0
        let totalBlank = m.preBlank + postBlankAll
        penalty += -30 * totalBlank
        penalty += 6 * postBlankAll
        let ind = m.indent != -1 ? m.indent : m.postIndent
        indentSum += ind
        let blanks = totalBlank > 0
        if ind == -1 || m.preIndent == -1 {
            // nothing more
        } else if ind > m.preIndent {
            penalty += blanks ? 10 : -4
        } else if ind == m.preIndent {
            // nothing more
        } else {
            if m.postIndent != -1 && m.postIndent > ind {
                penalty += blanks ? 17 : 24
            } else {
                penalty += blanks ? 17 : 23
            }
        }
        return SplitScore(indentSum: indentSum, penalty: penalty)
    }

    /// Compare two split scores (spec §6): negative means `a` is better.
    static func compare(_ a: SplitScore, _ b: SplitScore) -> Int {
        let d = a.indentSum - b.indentSum
        let sign = d > 0 ? 1 : (d < 0 ? -1 : 0)
        return 60 * sign + (a.penalty - b.penalty)
    }
}
