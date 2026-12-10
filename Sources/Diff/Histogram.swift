// Histogram diff, written from the behavior spec
// (docs/spec/git-diff-behavior.md §7) and the JGit histogram algorithm
// (Eclipse Distribution License / BSD-3-Clause; see THIRD_PARTY_NOTICES.md).
//
// Histogram recursively finds the longest common *run* of lines whose
// per-line frequency is minimal (the "histogram" heuristic), anchors on
// that run, and recurses on the sub-ranges around it. When no such run is
// found it falls back to the classic Myers path (spec §2 and §3) on the
// sub-range.
//
// Like git, the recursion marks which lines are "changed" (deleted or
// inserted) directly in the shared changed-flag arrays; the kept lines are
// the unmarked ones. `ScriptBuilder` then reconstructs the script the way
// git's `xdl_build_script` does, so the output is byte-for-byte identical
// to `git diff --diff-algorithm=histogram`.
//
// Lines are matched by their global rank (`globalRank`), which equals
// git's `minimal_perfect_hash`: `rank(old[i]) == rank(new[j])` iff
// `old[i] == new[j]`.

import Foundation

enum Histogram {
    /// Compute the histogram changed-line flags for `old` and `new`: the
    /// lines the algorithm marks as deleted (old) or inserted (new),
    /// before compaction.
    static func flags<E: Hashable>(old: [E], new: [E]) -> ([Bool], [Bool]) {
        let n = old.count, m = new.count
        let (r1, r2) = globalRank(old: old, new: new)
        var changed1 = [Bool](repeating: false, count: n)
        var changed2 = [Bool](repeating: false, count: m)
        rec(old: old, new: new, r1: r1, r2: r2,
            line1: 1, count1: n, line2: 1, count2: m,
            changed1: &changed1, changed2: &changed2)
        return (changed1, changed2)
    }

    /// Compute the histogram edit script transforming `old` into `new`.
    static func editScript<E: Hashable>(old: [E], new: [E]) -> [EditOperation<E>] {
        let (changed1, changed2) = flags(old: old, new: new)
        return ScriptBuilder.buildScript(changed1: changed1, changed2: changed2,
                                 old: old, new: new)
    }

    // MARK: - Recursion (histogram_diff)

    /// `line1`/`line2` are 1-based (git convention); `count1`/`count2` are
    /// the number of lines in each range. Writes into the shared changed
    /// arrays at absolute (0-based) indices.
    private static func rec<E: Hashable>(
        old: [E], new: [E], r1: [Int], r2: [Int],
        line1: Int, count1: Int, line2: Int, count2: Int,
        changed1: inout [Bool], changed2: inout [Bool]
    ) {
        var line1 = line1, count1 = count1, line2 = line2, count2 = count2
        let end1 = line1 + count1 - 1, end2 = line2 + count2 - 1
        var lcs = Region()

        // Tail-recursion loop (git's `redo:` label).
        while true {
            lcs = Region()
            if count1 <= 0 && count2 <= 0 { return }
            if count1 == 0 {
                for i in (line2 - 1)..<line2 - 1 + count2 { changed2[i] = true }
                return
            }
            if count2 == 0 {
                for i in (line1 - 1)..<line1 - 1 + count1 { changed1[i] = true }
                return
            }

            let lcsFound = findLCS(old: old, new: new, r1: r1, r2: r2,
                                   line1: line1, count1: count1,
                                   line2: line2, count2: count2, lcs: &lcs)
            if lcsFound < 0 { return }
            if lcsFound == 1 {
                // fall_back_to_classic_diff: a fresh Myers on this range.
                // No edit-distance cap here: this is the histogram path's
                // internal fallback, and the cap is a caller-facing option.
                try? MyersSearch.rec(old: old, new: new,
                          off1: line1 - 1, lim1: line1 - 1 + count1,
                          off2: line2 - 1, lim2: line2 - 1 + count2,
                          changed1: &changed1, changed2: &changed2)
                return
            }
            if lcs.begin1 == 0 && lcs.begin2 == 0 {
                for i in (line1 - 1)..<line1 - 1 + count1 { changed1[i] = true }
                for i in (line2 - 1)..<line2 - 1 + count2 { changed2[i] = true }
                return
            }
            // Recurse on the range before the lcs.
            rec(old: old, new: new, r1: r1, r2: r2,
                line1: line1, count1: lcs.begin1 - line1,
                line2: line2, count2: lcs.begin2 - line2,
                changed1: &changed1, changed2: &changed2)
            // Tail: recurse on the range after the lcs.
            count1 = end1 - lcs.end1
            line1 = lcs.end1 + 1
            count2 = end2 - lcs.end2
            line2 = lcs.end2 + 1
        }
    }

    // MARK: - find_lcs

    private static func findLCS<E: Hashable>(
        old: [E], new: [E], r1: [Int], r2: [Int],
        line1: Int, count1: Int, line2: Int, count2: Int,
        lcs: inout Region
    ) -> Int {
        let end2 = line2 + count2 - 1
        var index = HistIndex(r1: r1, r2: r2, line1: line1, count1: count1)
        if index.scanA(line1: line1, count1: count1) != 0 { return -1 }
        index.cnt = index.maxChainLength + 1

        var bPtr = line2
        while bPtr <= end2 {
            bPtr = tryLCS(index: &index, lcs: &lcs, bPtr: bPtr,
                          line1: line1, count1: count1, line2: line2, count2: count2)
        }

        if index.hasCommon && index.maxChainLength < index.cnt { return 1 }
        return 0
    }

    // MARK: - try_lcs

    private static func tryLCS(
        index: inout HistIndex, lcs: inout Region, bPtr: Int,
        line1: Int, count1: Int, line2: Int, count2: Int
    ) -> Int {
        let end1 = line1 + count1 - 1, end2 = line2 + count2 - 1
        var bNext = bPtr + 1
        var rec = index.records[index.tableHash(rank: index.r2[bPtr - 1])]
        while let r = rec {
            if r.cnt > index.cnt {
                if !index.hasCommon {
                    index.hasCommon = cmp(r1: index.r1, r2: index.r2,
                                          l1: r.ptr, l2: bPtr)
                }
                rec = r.next
                continue
            }
            var aStart = r.ptr
            if !cmp(r1: index.r1, r2: index.r2, l1: aStart, l2: bPtr) {
                rec = r.next
                continue
            }
            index.hasCommon = true
            while true {
                var shouldBreak = false
                var np = index.nextPtrs[aStart - index.ptrShift]
                var bs = bPtr
                var ae = aStart
                var be = bs
                var rc = r.cnt

                while aStart > line1 && bs > line2
                      && cmp(r1: index.r1, r2: index.r2, l1: aStart - 1, l2: bs - 1) {
                    aStart -= 1; bs -= 1
                    if rc > 1 { rc = min(rc, index.cntOf(aStart)) }
                }
                while ae < end1 && be < end2
                      && cmp(r1: index.r1, r2: index.r2, l1: ae + 1, l2: be + 1) {
                    ae += 1; be += 1
                    if rc > 1 { rc = min(rc, index.cntOf(ae)) }
                }

                if bNext <= be { bNext = be + 1 }
                if (lcs.end1 - lcs.begin1) < (ae - aStart) || rc < index.cnt {
                    lcs.begin1 = aStart; lcs.begin2 = bs
                    lcs.end1 = ae; lcs.end2 = be
                    index.cnt = rc
                }

                if np == 0 { break }
                while np <= ae {
                    np = index.nextPtrs[np - index.ptrShift]
                    if np == 0 { shouldBreak = true; break }
                }
                if shouldBreak { break }
                aStart = np
            }
            rec = r.next
        }
        return bNext
    }

    // cmp_recs: the two 1-based lines have the same rank.
    private static func cmp(r1: [Int], r2: [Int], l1: Int, l2: Int) -> Bool {
        r1[l1 - 1] == r2[l2 - 1]
    }
}

// MARK: - Region

struct Region {
    var begin1 = 0, end1 = 0
    var begin2 = 0, end2 = 0
}

// MARK: - HistIndex (struct histindex)

extension Histogram {
    /// A record in the histogram index, mirroring git's `struct record`.
    final class Record {
        var ptr: Int
        var cnt: Int
        var next: Record?
        init(ptr: Int, cnt: Int) {
            self.ptr = ptr
            self.cnt = cnt
        }
    }

    /// The histogram index for a range, mirroring git's `struct histindex`.
    ///
    /// `line1` is 1-based; `count1` the range size. `ptrShift = line1` so
    /// that `line_map[line - ptrShift]` and `next_ptrs[ptr - ptrShift]`
    /// index the 0-based arrays directly.
    struct HistIndex {
        let r1: [Int]
        let r2: [Int]
        let ptrShift: Int
        let tableBits: Int
        let maxChainLength = 64
        var hasCommon = false
        var cnt = 0
        var records: [Record?]
        var lineMap: [Record?]
        var nextPtrs: [Int]

        init(r1: [Int], r2: [Int], line1: Int, count1: Int) {
            self.r1 = r1
            self.r2 = r2
            self.ptrShift = line1
            self.tableBits = hashBits(count1)
            let recordsSize = 1 << tableBits
            self.records = [Record?](repeating: nil, count: recordsSize)
            self.lineMap = [Record?](repeating: nil, count: count1)
            self.nextPtrs = [Int](repeating: 0, count: count1)
        }

        // XDL_HASHLONG(rank, table_bits): the table bucket for a rank.
        func tableHash(rank: Int) -> Int {
            rank & ((1 << tableBits) - 1)
        }

        // LINE_MAP(index, ptr) -> the record for 1-based line `ptr`.
        func record(at ptr: Int) -> Record? {
            lineMap[ptr - ptrShift]
        }

        // CNT(index, ptr) -> the count of the record for 1-based line `ptr`.
        func cntOf(_ ptr: Int) -> Int {
            lineMap[ptr - ptrShift]!.cnt
        }

        // scanA: build the record chains for the first file.
        mutating func scanA(line1: Int, count1: Int) -> Int {
            let end1 = line1 + count1 - 1
            var ptr = end1
            while ptr >= line1 {
                let tblIdx = tableHash(rank: r1[ptr - 1])
                var rec = records[tblIdx]
                var chainLen = 0
                while let r = rec {
                    if r1[r.ptr - 1] == r1[ptr - 1] {
                        // ptr is identical to another element: insert it on
                        // the front of the existing chain.
                        nextPtrs[ptr - ptrShift] = r.ptr
                        r.ptr = ptr
                        r.cnt = min(Int.max, r.cnt + 1)
                        lineMap[ptr - ptrShift] = r
                        break
                    }
                    rec = r.next
                    chainLen += 1
                }
                if chainLen == maxChainLength { return -1 }
                if rec == nil {
                    // First time we have seen this element: new chain.
                    let newRec = Record(ptr: ptr, cnt: 1)
                    newRec.next = records[tblIdx]
                    records[tblIdx] = newRec
                    lineMap[ptr - ptrShift] = newRec
                }
                ptr -= 1
            }
            return 0
        }
    }
}

// MARK: - hashbits (xdl_hashbits)

// xdl_hashbits: the number of bits so that 2^bits >= n, matching git's
// xdl_hashbits in xutils.c.
func hashBits(_ n: Int) -> Int {
    var bits = 0
    while (1 << bits) < n { bits += 1 }
    return bits
}
