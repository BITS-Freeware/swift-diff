// Myers O(ND) diff with the linear-space refinement (divide and conquer).
//
// Produces a minimal edit script (keep/insert/delete) transforming `old`
// into `new`.
//
// This is a faithful port of git's xdiff (xdiffi.c, `xdl_recs_cmp`,
// `xdl_split` and `xdl_build_script`), which is the algorithm
// `git diff --diff-algorithm=myers` uses. Matching it exactly — including
// the common prefix/suffix shrink at each recursion level, the
// parity-selected inline meeting test, the high-to-low diagonal iteration,
// and the changed-flag reconstruction of the script — is what makes the
// edit script (and hence the rendered hunks) byte-for-byte identical to
// git's.
//
// The recursion marks which lines are "changed" (deleted or inserted). The
// kept lines are the unmarked ones. `buildScript` then walks the two
// changed-flag arrays the way git's `xdl_build_script` does and emits
// keep/insert/delete groups.
//
// Coordinates are absolute indices into `old`/`new` (off1/lim1 for old,
// off2/lim2 for new). The diagonal coordinate is d = i1 - i2, which ranges
// over [off1 - lim2, lim1 - off2] and, over the whole grid, over [-m, n].
// The shared kvdf/kvdb arrays are indexed by d + offset, where
// offset = m + 1, so every index stays in [1, n + m + 1].
//
// kvdf[d] = furthest i1 (forward x) reached on diagonal d from the top-left
// corner of the current box. kvdb[d] = furthest i1 (backward x) reached on
// diagonal d from the bottom-right corner. Unreached diagonals read as -1
// (forward) or Int.max (backward) so a predecessor read never yields a
// too-small / too-large i1.

import Foundation

/// A global, first-seen-order rank over the union of `old` and `new`,
/// matching git's `minimal_perfect_hash` (xprepare.c `xdl_classify_record`):
/// one shared classifier is used across both files, so
/// `rank(old[i]) == rank(new[j])` if and only if `old[i] == new[j]`.
///
/// Patience and histogram match lines by this rank, so computing it once
/// over the whole pair lets both algorithms compare lines in O(1) without
/// re-hashing the element itself.
func globalRank<E: Hashable>(old: [E], new: [E]) -> ([Int], [Int]) {
    var rank: [E: Int] = [:]
    var next = 0
    func r(_ e: E) -> Int {
        if let v = rank[e] { return v }
        rank[e] = next
        next += 1
        return next - 1
    }
    var r1 = [Int](repeating: 0, count: old.count)
    for i in 0..<old.count { r1[i] = r(old[i]) }
    var r2 = [Int](repeating: 0, count: new.count)
    for j in 0..<new.count { r2[j] = r(new[j]) }
    return (r1, r2)
}

enum Myers {
    /// Compute a minimal edit script transforming `old` into `new`.
    static func editScript<E: Hashable>(old: [E], new: [E]) -> [EditOperation<E>] {
        let n = old.count, m = new.count
        let size = n + m + 3
        var kvdf = [Int](repeating: -1, count: size)
        var kvdb = [Int](repeating: Int.max, count: size)
        var changed1 = [Bool](repeating: false, count: n)
        var changed2 = [Bool](repeating: false, count: m)
        rec(old: old, new: new, off1: 0, lim1: n, off2: 0, lim2: m,
            kvdf: &kvdf, kvdb: &kvdb, changed1: &changed1, changed2: &changed2)
        return buildScript(changed1: changed1, changed2: changed2,
                           old: old, new: new)
    }

    // MARK: - Divide et Impera (xdl_recs_cmp)

    // Internal so the patience and histogram algorithms can use this as
    // their classic-diff fallback (git's `xdl_fall_back_diff` runs a fresh
    // Myers on the sub-range). It writes into the shared changed-flag
    // arrays at absolute indices, which is exactly the copy-back git does.
    static func rec<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        kvdf: inout [Int], kvdb: inout [Int],
        changed1: inout [Bool], changed2: inout [Bool]
    ) {
        // Shrink the box by walking through each diagonal snake (SW and NE).
        var o1 = off1, l1 = lim1, o2 = off2, l2 = lim2
        while o1 < l1 && o2 < l2 && old[o1] == new[o2] { o1 += 1; o2 += 1 }
        while o1 < l1 && o2 < l2 && old[l1 - 1] == new[l2 - 1] { l1 -= 1; l2 -= 1 }

        // If one dimension is empty, the rest of the other is all changed.
        if o1 == l1 {
            for i in o2..<l2 { changed2[i] = true }
            return
        }
        if o2 == l2 {
            for i in o1..<l1 { changed1[i] = true }
            return
        }

        // Divide ...
        let (s1, s2) = split(old: old, new: new,
                             off1: o1, lim1: l1, off2: o2, lim2: l2,
                             kvdf: &kvdf, kvdb: &kvdb)

        // ... et Impera.
        rec(old: old, new: new, off1: o1, lim1: s1, off2: o2, lim2: s2,
            kvdf: &kvdf, kvdb: &kvdb, changed1: &changed1, changed2: &changed2)
        rec(old: old, new: new, off1: s1, lim1: l1, off2: s2, lim2: l2,
            kvdf: &kvdf, kvdb: &kvdb, changed1: &changed1, changed2: &changed2)
    }

    // MARK: - Box splitting (xdl_split)

    /// Split the box [off1, lim1) x [off2, lim2) at a point (s1, s2) on the
    /// shortest edit path. Returns the split point in absolute coordinates.
    private static func split<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        kvdf: inout [Int], kvdb: inout [Int]
    ) -> (i1: Int, i2: Int) {
        let offset = new.count + 1
        let dmin = off1 - lim2
        let dmax = lim1 - off2
        let fmid = off1 - off2
        let bmid = lim1 - lim2
        let odd = ((fmid - bmid) & 1) != 0

        var fmin = fmid, fmax = fmid
        var bmin = bmid, bmax = bmid

        // Set initial diagonal values for both forward and backward path.
        kvdf[offset + fmid] = off1
        kvdb[offset + bmid] = lim1

        while true {
            // Extend the forward diagonal domain by one.
            if fmin > dmin {
                fmin -= 1
                kvdf[offset + fmin - 1] = -1
            } else {
                fmin += 1
            }
            if fmax < dmax {
                fmax += 1
                kvdf[offset + fmax + 1] = -1
            } else {
                fmax -= 1
            }

            // Forward loop, high-to-low.
            var d = fmax
            while d >= fmin {
                if kvdf[offset + d - 1] >= kvdf[offset + d + 1] {
                    var i1 = kvdf[offset + d - 1] + 1
                    var i2 = i1 - d
                    while i1 < lim1 && i2 < lim2 && old[i1] == new[i2] {
                        i1 += 1; i2 += 1
                    }
                    kvdf[offset + d] = i1
                    if odd && bmin <= d && d <= bmax && kvdb[offset + d] <= i1 {
                        return (i1, i2)
                    }
                } else {
                    var i1 = kvdf[offset + d + 1]
                    var i2 = i1 - d
                    while i1 < lim1 && i2 < lim2 && old[i1] == new[i2] {
                        i1 += 1; i2 += 1
                    }
                    kvdf[offset + d] = i1
                    if odd && bmin <= d && d <= bmax && kvdb[offset + d] <= i1 {
                        return (i1, i2)
                    }
                }
                d -= 2
            }

            // Extend the backward diagonal domain by one.
            if bmin > dmin {
                bmin -= 1
                kvdb[offset + bmin - 1] = Int.max
            } else {
                bmin += 1
            }
            if bmax < dmax {
                bmax += 1
                kvdb[offset + bmax + 1] = Int.max
            } else {
                bmax -= 1
            }

            // Backward loop, high-to-low.
            d = bmax
            while d >= bmin {
                if kvdb[offset + d - 1] < kvdb[offset + d + 1] {
                    var i1 = kvdb[offset + d - 1]
                    var i2 = i1 - d
                    while i1 > off1 && i2 > off2 && old[i1 - 1] == new[i2 - 1] {
                        i1 -= 1; i2 -= 1
                    }
                    kvdb[offset + d] = i1
                    if !odd && fmin <= d && d <= fmax && i1 <= kvdf[offset + d] {
                        return (i1, i2)
                    }
                } else {
                    var i1 = kvdb[offset + d + 1] - 1
                    var i2 = i1 - d
                    while i1 > off1 && i2 > off2 && old[i1 - 1] == new[i2 - 1] {
                        i1 -= 1; i2 -= 1
                    }
                    kvdb[offset + d] = i1
                    if !odd && fmin <= d && d <= fmax && i1 <= kvdf[offset + d] {
                        return (i1, i2)
                    }
                }
                d -= 2
            }
        }
    }

    // MARK: - Script reconstruction (xdl_build_script)

    /// Reconstruct the edit script from the changed flags, walking the two
    /// arrays in lockstep from the end exactly as git's `xdl_build_script`
    /// does. A line is kept when it is unmarked on its side; a run of
    /// marked lines on one side (with none on the other) is an insertion or
    /// deletion.
    ///
    /// Internal so the patience and histogram algorithms — which mark the
    /// same changed-flag arrays directly — can reuse this exact
    /// reconstruction (git's `xdl_build_script`).
    static func buildScript<E: Hashable>(
        changed1: [Bool], changed2: [Bool],
        old: [E], new: [E]
    ) -> [EditOperation<E>] {
        var ops: [EditOperation<E>] = []
        var i1 = old.count, i2 = new.count
        var keep = 0
        while i1 > 0 || i2 > 0 {
            // Advance through kept lines (unmarked on both sides).
            while i1 > 0 && i2 > 0 && !changed1[i1 - 1] && !changed2[i2 - 1] {
                i1 -= 1; i2 -= 1; keep += 1
            }
            if i1 == 0 && i2 == 0 { break }
            if keep > 0 { ops.append(.keep(count: keep)); keep = 0 }
            // Collect the changed group on both sides.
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
