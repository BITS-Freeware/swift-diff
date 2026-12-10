// Turning changed-flag arrays into an edit script (spec §5) and the Myers
// line-preparation pass (spec §2). Both are rewritten from
// docs/spec/git-diff-behavior.md — spec sections 2 and 5 — in our own words.
// Nothing here is a port of git's code.

import Foundation

/// The edit script builder: spec §5. Walk both files from the end to the
/// start together. Whenever the line just before the current position is
/// changed in either file, collect the run of changed lines ending there in
/// the old file and the run ending there in the new file (either may be
/// empty). That pair is one change: delete the old run, insert the new run.
/// The unchanged lines between changes are kept. Deletions print before
/// insertions within a change.
enum ScriptBuilder {
    static func buildScript<E: Hashable>(
        changed1: [Bool], changed2: [Bool],
        old: [E], new: [E]
    ) -> [EditOperation<E>] {
        var ops: [EditOperation<E>] = []
        var i1 = old.count, i2 = new.count
        var keep = 0
        while i1 > 0 || i2 > 0 {
            // When one file is exhausted, every remaining line of the
            // other is an insertion or deletion, whatever its flag says:
            // the flags of the two files are not required to agree on
            // which lines are changed once one side runs out. Without
            // this, the walk below spins when the exhausted file's cursor
            // meets an unchanged line in the other file.
            if i1 == 0 {
                if keep > 0 { ops.append(.keep(count: keep)); keep = 0 }
                ops.append(.insert(count: i2))
                break
            }
            if i2 == 0 {
                if keep > 0 { ops.append(.keep(count: keep)); keep = 0 }
                ops.append(.delete(count: i1))
                break
            }
            while i1 > 0 && i2 > 0 && !changed1[i1 - 1] && !changed2[i2 - 1] {
                i1 -= 1; i2 -= 1; keep += 1
            }
            if i1 == 0 && i2 == 0 { break }
            if keep > 0 { ops.append(.keep(count: keep)); keep = 0 }
            var c1 = 0, c2 = 0
            while i1 > 0 && changed1[i1 - 1] { i1 -= 1; c1 += 1 }
            while i2 > 0 && changed2[i2 - 1] { i2 -= 1; c2 += 1 }
            if c1 > 0 { ops.append(.delete(count: c1)) }
            if c2 > 0 { ops.append(.insert(count: c2)) }
        }
        if keep > 0 { ops.append(.keep(count: keep)) }
        return ops.reversed()
    }
}

/// The rough square root rule from spec §2: starts at 1, doubles once
/// for every two bits of `n` (shift `n` right by two until it is 0,
/// doubling each time). So r(0)=1, r(1..3)=2, r(4..15)=4, r(16..63)=8.
func rootEstimate(_ n: Int) -> Int {
    var r = 1
    var m = n
    while m > 0 {
        m >>= 2
        r <<= 1
    }
    return r
}

/// The cap on the rough square root.
let rootCap = 1024

/// Myers line preparation: spec §2. Trims the common ends, classifies the
/// remaining middle lines, and decides which of the "investigate" lines are
/// kept for the search. Only the Myers path runs this; patience and
/// histogram see every line.
struct LinePreparation<Line: Hashable> {
    /// The kept old line indices (absolute).
    let oldKept: [Int]
    /// The kept new line indices (absolute).
    let newKept: [Int]
    /// Start of the middle region (after trimming common ends).
    let start: Int
    /// End of the middle region in the old file.
    let oldEnd: Int
    /// End of the middle region in the new file.
    let newEnd: Int

    /// Trim the ends, classify, decide. Returns the kept line indices.
    static func prepare(old: [Line], new: [Line],
                        rank0: [Int], rank1: [Int],
                        minimal: Bool = false) -> LinePreparation<Line> {
        let n = old.count, m = new.count
        // 1. Trim the ends: count equal lines at the start of both files,
        //    then, among the lines that remain, equal lines at the end.
        var start = 0
        let minLen = min(n, m)
        while start < minLen && old[start] == new[start] { start += 1 }
        var oldEnd = n, newEnd = m
        while oldEnd > start && newEnd > start && old[oldEnd - 1] == new[newEnd - 1] {
            oldEnd -= 1; newEnd -= 1
        }
        let oldMiddle = start..<oldEnd
        let newMiddle = start..<newEnd

        // 2. Classify. For each remaining old line, count how many times an
        //    equal line occurs in the whole new file; same for new lines
        //    against the old file. One count table per file, built in a
        //    single pass (spec §2): counting by scanning the other file
        //    once per line would be quadratic.
        // The tables are sized by the largest rank seen in either file: a
        // rank can appear in only one file, but the other file's table is
        // indexed by it, so size both by the global maximum.
        let maxRank = max(rank0.max() ?? -1, rank1.max() ?? -1)
        var newCountTable = [Int](repeating: 0, count: maxRank + 1)
        for r in rank1 { newCountTable[r] += 1 }
        var oldCountTable = [Int](repeating: 0, count: maxRank + 1)
        for r in rank0 { oldCountTable[r] += 1 }
        func countInNew(_ i: Int) -> Int { newCountTable[rank0[i]] }
        func countInOld(_ j: Int) -> Int { oldCountTable[rank1[j]] }
        let oldLimit = minimal ? Int.max : min(rootEstimate(oldMiddle.count), rootCap)
        let newLimit = minimal ? Int.max : min(rootEstimate(newMiddle.count), rootCap)

        // 0 = discard, 1 = keep, 2 = investigate
        var oldClass = [Int](repeating: 1, count: n)
        for i in oldMiddle {
            let count = countInNew(i)
            if count == 0 {
                oldClass[i] = 0
            } else if count < oldLimit {
                oldClass[i] = 1
            } else {
                oldClass[i] = 2
            }
        }
        var newClass = [Int](repeating: 1, count: m)
        for j in newMiddle {
            let count = countInOld(j)
            if count == 0 {
                newClass[j] = 0
            } else if count < newLimit {
                newClass[j] = 1
            } else {
                newClass[j] = 2
            }
        }

        // 3. Decide the investigate lines. The decisions use the original
        //    classes of the neighbors (0/1/2), not the decisions already made.
        //    Walk a direction from `i`: count discarded lines (d) and lines
        //    to investigate (m, starting at 1 for line `i` itself), stopping
        //    at the first kept line.
        func countNeighbors(_ cls: [Int], from start: Int, direction: Int,
                            middle: Range<Int>) -> (d: Int, m: Int) {
            var d = 0, m = 1
            var k = start
            var steps = 0
            while steps < 100 && k >= middle.lowerBound && k < middle.upperBound {
                let c = cls[k]
                if c == 0 { d += 1 } else if c == 2 { m += 1 } else { break }
                k += direction
                steps += 1
            }
            return (d, m)
        }

        func decide(_ index: Int, middle: Range<Int>, classes: [Int]) -> Int {
            let (d0, m0) = countNeighbors(classes, from: index - 1, direction: -1, middle: middle)
            if d0 == 0 { return 1 }
            let (d1, m1) = countNeighbors(classes, from: index + 1, direction: 1, middle: middle)
            if d1 == 0 { return 1 }
            let d = d0 + d1, m = m0 + m1
            if 4 * m < m + d { return 0 }
            return 1
        }

        var decidedOld = oldClass
        if !minimal {
            for i in oldMiddle where oldClass[i] == 2 {
                decidedOld[i] = decide(i, middle: oldMiddle, classes: oldClass)
            }
        }
        var decidedNew = newClass
        if !minimal {
            for j in newMiddle where newClass[j] == 2 {
                decidedNew[j] = decide(j, middle: newMiddle, classes: newClass)
            }
        }

        var oldKept: [Int] = []
        for i in oldMiddle where decidedOld[i] == 1 { oldKept.append(i) }
        var newKept: [Int] = []
        for j in newMiddle where decidedNew[j] == 1 { newKept.append(j) }
        return LinePreparation(oldKept: oldKept, newKept: newKept, start: start, oldEnd: oldEnd, newEnd: newEnd)
    }
}
