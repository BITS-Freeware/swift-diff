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
    /// hold the compacted flags. The pass runs twice: first over the old
    /// file's flags (new as "the other"), then over the new file's flags
    /// (old as "the other") — spec §6.
    static func run(old: [String], new: [String],
                    changed1: inout [Bool],
                    changed2: inout [Bool]) {
        compactPass(lines: old, flags: &changed1, other: changed2)
        compactPass(lines: new, flags: &changed2, other: changed1)
    }

    // MARK: The group walk (spec §6)

    /// One pass of compaction over `lines`' flags, with `other` as the
    /// other file's flags (read-only).
    private static func compactPass(lines: [String], flags: inout [Bool],
                                    other: [Bool]) {
        // The other file's flags never change during this pass, so its
        // unchanged lines can be computed once.
        let otherUnchanged = other.indices.filter { !other[$0] }
        let otherCount = other.count
        // This file's unchanged-line positions, kept in a sorted array that
        // slides update in place (spec §6: step this file's groups locally,
        // never from the top). A slide up removes the line at `s-1` from
        // the unchanged set and adds `e-1`; a slide down removes `e` and
        // adds `s`. Both are single-element edits at a known position, so
        // the array stays sorted with O(1) work per slide.
        var unchanged = flags.indices.filter { !flags[$0] }
        var k = 0
        while k <= unchanged.count {
            var (s, e) = groupRange(unchanged: unchanged, k: k, n: flags.count)
            if s == e { k += 1; continue }
            // Non-empty group.
            // Step 1: repeat until the group's size stops changing.
            var endMatchingOther: Int? = nil
            var earliestEnd = e
            var size = e - s
            repeat {
                // Slide up as far as it goes.
                while canSlideUp(lines: lines, flags: flags, s: s, e: e) {
                    slideUp(flags: &flags, s: s, e: e)
                    k -= 1
                    // slideUp made `s-1` changed and `e-1` unchanged:
                    // remove `s-1` from the unchanged set, add `e-1`.
                    removePosition(&unchanged, s - 1)
                    insertPosition(&unchanged, e - 1)
                    (s, e) = groupRange(unchanged: unchanged, k: k, n: flags.count)
                }
                earliestEnd = e
                if otherGroupNonEmpty(otherUnchanged: otherUnchanged,
                                      otherCount: otherCount, k: k) {
                    endMatchingOther = e
                } else {
                    endMatchingOther = nil
                }
                // Slide down as far as it goes.
                while canSlideDown(lines: lines, flags: flags, s: s, e: e) {
                    slideDown(flags: &flags, s: s, e: e)
                    k += 1
                    // slideDown made `s` unchanged and `e` changed:
                    // remove `e` from the unchanged set, add `s`.
                    removePosition(&unchanged, e)
                    insertPosition(&unchanged, s)
                    (s, e) = groupRange(unchanged: unchanged, k: k, n: flags.count)
                    if otherGroupNonEmpty(otherUnchanged: otherUnchanged,
                                         otherCount: otherCount, k: k) {
                        endMatchingOther = e
                    }
                }
                let newSize = e - s
                if newSize == size { break }
                size = newSize
            } while (true)
            // Step 2: choose the final place.
            if e == earliestEnd {
                // cannot move; leave it
            } else if endMatchingOther != nil {
                while !otherGroupNonEmpty(otherUnchanged: otherUnchanged,
                                          otherCount: otherCount, k: k) {
                    slideUp(flags: &flags, s: s, e: e)
                    k -= 1
                    removePosition(&unchanged, s - 1)
                    insertPosition(&unchanged, e - 1)
                    (s, e) = groupRange(unchanged: unchanged, k: k, n: flags.count)
                }
            } else {
                let size = e - s
                let lo = max(earliestEnd, e - size - 1, e - 100)
                var bestT = e
                var best: SplitScore? = nil
                for t in lo...e {
                    let sc = scoreCandidate(lines: lines, t: t, size: size)
                    if best == nil || compare(sc, best!) <= 0 {
                        best = sc
                        bestT = t
                    }
                }
                while e > bestT {
                    slideUp(flags: &flags, s: s, e: e)
                    k -= 1
                    removePosition(&unchanged, s - 1)
                    insertPosition(&unchanged, e - 1)
                    (s, e) = groupRange(unchanged: unchanged, k: k, n: flags.count)
                }
            }
            // Step 3 (histogram only) is added in substep 5.
            k += 1
        }
    }

    /// Remove a position from the sorted unchanged-line array, if present.
    private static func removePosition(_ unchanged: inout [Int], _ pos: Int) {
        if let idx = unchanged.firstIndex(of: pos) {
            unchanged.remove(at: idx)
        }
    }

    /// Insert a position into the sorted unchanged-line array, keeping it
    /// sorted.
    private static func insertPosition(_ unchanged: inout [Int], _ pos: Int) {
        let idx = unchanged.firstIndex { $0 > pos } ?? unchanged.count
        unchanged.insert(pos, at: idx)
    }

    /// The number of unchanged lines in `flags`.
    private static func unchangedCount(_ flags: [Bool]) -> Int {
        flags.reduce(0) { $0 + ($1 ? 0 : 1) }
    }

    /// The range of group number `k` (the count of unchanged lines before
    /// it) in the current `flags`: `start` is just after the (k-1)-th
    /// unchanged line, `end` is the k-th unchanged line (or the end).
    ///
    /// The unchanged-line positions are kept in a sorted array that the
    /// caller maintains across slides (spec §6: step this file's groups
    /// locally). Finding group `k` is then a single index into that array:
    /// `start` is `unchanged[k-1] + 1` and `end` is `unchanged[k]` (or the
    /// end of the file). Walking the flags from the top for every group
    /// would make the pass quadratic.
    private static func groupRange(unchanged: [Int], k: Int, n: Int)
        -> (Int, Int) {
        let start = k == 0 ? 0 : unchanged[k - 1] + 1
        let end = k < unchanged.count ? unchanged[k] : n
        return (start, end)
    }

    /// Whether the other file's group number `k` is non-empty.
    private static func otherGroupNonEmpty(otherUnchanged: [Int],
                                           otherCount: Int, k: Int)
        -> Bool {
        let (s, e) = groupRange(unchanged: otherUnchanged, k: k,
                                n: otherCount)
        return s < e
    }

    /// A group `[s, e)` can slide up by one when `s > 0` and line `s-1`
    /// equals line `e-1`.
    private static func canSlideUp(lines: [String], flags: [Bool],
                                   s: Int, e: Int) -> Bool {
        guard s > 0, e > 0 else { return false }
        return lines[s - 1] == lines[e - 1]
    }

    /// A group `[s, e)` can slide down by one when `e` is before the end of
    /// the file and line `s` equals line `e`.
    private static func canSlideDown(lines: [String], flags: [Bool],
                                     s: Int, e: Int) -> Bool {
        guard e < lines.count else { return false }
        return lines[s] == lines[e]
    }

    /// Slide the group up by one line: line `s-1` becomes changed and line
    /// `e-1` becomes unchanged. Any changed lines right before the new start
    /// are absorbed by re-reading the group range from the flags.
    private static func slideUp(flags: inout [Bool], s: Int, e: Int) {
        flags[s - 1] = true
        flags[e - 1] = false
    }

    /// Slide the group down by one line: line `s` becomes unchanged and
    /// line `e` becomes changed. Any changed lines right after the new end
    /// are absorbed by re-reading the group range from the flags.
    private static func slideDown(flags: inout [Bool], s: Int, e: Int) {
        flags[s] = false
        flags[e] = true
    }

    /// The score of a candidate end `t` for a group of `size`: the sum of
    /// the split scores at `t` and at `t - size`.
    private static func scoreCandidate(lines: [String], t: Int, size: Int)
        -> SplitScore {
        let a = splitScore(lines: lines, t: t)
        let b = splitScore(lines: lines, t: t - size)
        return SplitScore(indentSum: a.indentSum + b.indentSum,
                          penalty: a.penalty + b.penalty)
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
