// Myers O(ND) diff with the linear-space refinement (divide and conquer).
//
// Rewritten from the behavior spec (docs/spec/git-diff-behavior.md §2 and §3);
// this is not a port of git's LGPL-licensed code. The top-level entry point
// is in Myers.swift; this file holds the box recursion itself.
import Foundation

enum MyersSearch {
    // Internal so the patience and histogram algorithms can use this as
    // their classic-diff fallback (git's Myers on a sub-range). Writes into
    // the shared changed-flag arrays at absolute indices.
    static func rec<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        changed1: inout [Bool], changed2: inout [Bool],
        needMin: Bool = false,
        maxEditDistance: Int? = nil
    ) throws {
        try recInternal(old: old, new: new,
                        off1: off1, lim1: lim1, off2: off2, lim2: lim2,
                        changed1: &changed1, changed2: &changed2,
                        needMin: needMin, maxEditDistance: maxEditDistance)
    }

    private static func recInternal<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        changed1: inout [Bool], changed2: inout [Bool],
        needMin: Bool,
        maxEditDistance: Int?
    ) throws {
        var o1 = off1, l1 = lim1, o2 = off2, l2 = lim2

        // Skip equal lines at the start and end of the box.
        while o1 < l1 && o2 < l2 && old[o1] == new[o2] { o1 += 1; o2 += 1 }
        while o1 < l1 && o2 < l2 && old[l1 - 1] == new[l2 - 1] { l1 -= 1; l2 -= 1 }

        if o1 == l1 {
            for i in o2..<l2 { changed2[i] = true }
            return
        }
        if o2 == l2 {
            for i in o1..<l1 { changed1[i] = true }
            return
        }

        let (s1, s2, minLow, minHigh) = try splitBox(
            old: old, new: new,
            off1: o1, lim1: l1, off2: o2, lim2: l2,
            needMin: needMin, maxEditDistance: maxEditDistance)

        try recInternal(old: old, new: new,
                        off1: o1, lim1: s1, off2: o2, lim2: s2,
                        changed1: &changed1, changed2: &changed2, needMin: minLow,
                        maxEditDistance: maxEditDistance)
        try recInternal(old: old, new: new,
                        off1: s1, lim1: l1, off2: s2, lim2: l2,
                        changed1: &changed1, changed2: &changed2, needMin: minHigh,
                        maxEditDistance: maxEditDistance)
    }
    // MARK: - Box splitting

    private static func splitBox<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        needMin: Bool,
        maxEditDistance: Int?
    ) throws -> (i1: Int, i2: Int, minLow: Bool, minHigh: Bool) {
        let dmin = off1 - lim2
        let dmax = lim1 - off2
        let fmid = off1 - off2
        let bmid = lim1 - lim2
        let odd = ((fmid - bmid) & 1) != 0

        // Dense slots: index k by k - dmin + 1, so slot 0 and the last one
        // are padding and are set to "unreachable" when the range grows.
        let count = dmax - dmin + 3
        var kvdf = [Int](repeating: -1, count: count)
        var kvdb = [Int](repeating: Int.max, count: count)

        func kidx(_ k: Int) -> Int { k - dmin + 1 }

        func setForward(_ k: Int, _ v: Int) { kvdf[kidx(k)] = v }
        func getForward(_ k: Int) -> Int { kvdf[kidx(k)] }
        func setBackward(_ k: Int, _ v: Int) { kvdb[kidx(k)] = v }
        func getBackward(_ k: Int) -> Int { kvdb[kidx(k)] }

        // Initialize: forward starts at off1 on the middle diagonal;
        // backward starts at lim1 on the backward middle diagonal.
        setForward(fmid, off1)
        setBackward(bmid, lim1)

        let n1 = lim1 - off1, n2 = lim2 - off2
        let maxCost = max(256, rootEstimate(n1 + n2 + 3))
        // The edit-distance cap (decision 0003): when the caller set one,
        // the search runs at most `cap` cost steps; if no split is found by
        // then, the box's edit distance is over the cap and the search
        // throws instead of running to the built-in limit.
        let costLimit = maxEditDistance.map { min(maxCost, $0) } ?? maxCost

        var fmin = fmid, fmax = fmid
        var bmin = bmid, bmax = bmid

        for cost in 1...costLimit {
            var longSnakeSeen = false

            // Grow the forward range by one diagonal.
            if fmin > dmin {
                fmin -= 1
                setForward(fmin - 1, -1)
            } else {
                fmin += 1
            }
            if fmax < dmax {
                fmax += 1
                setForward(fmax + 1, -1)
            } else {
                fmax -= 1
            }

            // Forward pass, high to low by 2.
            var forwardHit: (x: Int, y: Int)? = nil
            for k in stride(from: fmax, through: fmin, by: -2) {
                let v1 = getForward(k - 1)
                let v2 = getForward(k + 1)
                let x = (v1 >= v2) ? (v1 + 1) : v2
                let y = x - k
                var x2 = x, y2 = y
                while x2 < lim1 && y2 < lim2 && old[x2] == new[y2] { x2 += 1; y2 += 1 }
                setForward(k, x2)
                if x2 - x > 20 { longSnakeSeen = true }
                if odd && bmin <= k && k <= bmax && getBackward(k) != Int.max && getBackward(k) <= x2 {
                    forwardHit = (x2, y2)
                    break
                }
            }
            if let h = forwardHit { return (h.x, h.y, true, true) }

            // Grow the backward range by one diagonal.
            if bmin > dmin {
                bmin -= 1
                setBackward(bmin - 1, Int.max)
            } else {
                bmin += 1
            }
            if bmax < dmax {
                bmax += 1
                setBackward(bmax + 1, Int.max)
            } else {
                bmax -= 1
            }

            // Backward pass, high to low by 2.
            var backwardHit: (x: Int, y: Int)? = nil
            for k in stride(from: bmax, through: bmin, by: -2) {
                let v1 = getBackward(k - 1)
                let v2 = getBackward(k + 1)
                let x = (v1 < v2) ? v1 : (v2 - 1)
                var y = x - k
                var x2 = x, y2 = y
                while x2 > off1 && y2 > off2 && old[x2 - 1] == new[y2 - 1] { x2 -= 1; y2 -= 1 }
                setBackward(k, x2)
                if (v1 < v2 ? v1 : v2 - 1) - x2 > 20 { longSnakeSeen = true }
                if !odd && fmin <= k && k <= fmax && getForward(k) != -1 && x2 <= getForward(k) {
                    backwardHit = (x2, y2)
                    break
                }
            }
            if let h = backwardHit { return (h.x, h.y, true, true) }

            // If a minimal split is required, keep costing.
            if needMin {
                if cost >= costLimit {
                    if let cap = maxEditDistance {
                        throw DiffError.editDistanceExceeded(cap: cap)
                    }
                    return costLimitFallback(old: old, new: new,
                                             off1: off1, lim1: lim1, off2: off2, lim2: lim2,
                                             getForward: { getForward($0) },
                                             getBackward: { getBackward($0) },
                                             fmin: fmin, fmax: fmax, bmin: bmin, bmax: bmax)
                }
                continue
            }

            // Good-snake heuristic (only when a long snake was seen and c > 256).
            if longSnakeSeen && cost > 256 {
                // Forward: score (x - o1) + (y - o2) - |k - fmid|.
                var bestScore = 4 * cost
                var bestF: (x: Int, y: Int)? = nil
                for k in stride(from: fmax, through: fmin, by: -2) {
                    let x = getForward(k)
                    if x < 0 { continue }
                    let y = x - k
                    let score = (x - off1) + (y - off2) - abs(k - fmid)
                    if score <= bestScore { continue }
                    if x - off1 < 20 || y - off2 < 20 { continue }
                    if x >= lim1 || y >= lim2 { continue }
                    var ok = true
                    for t in 0..<20 where old[x - 1 - t] != new[y - 1 - t] { ok = false; break }
                    if !ok { continue }
                    bestScore = score
                    bestF = (x, y)
                }
                if let b = bestF { return (b.x, b.y, true, false) }

                // Backward: score (l1 - x) + (l2 - y) - |k - bmid|.
                var bestScoreB = 4 * cost
                var bestB: (x: Int, y: Int)? = nil
                for k in stride(from: bmax, through: bmin, by: -2) {
                    let x = getBackward(k)
                    if x == Int.max { continue }
                    let y = x - k
                    let score = (lim1 - x) + (lim2 - y) - abs(k - bmid)
                    if score <= bestScoreB { continue }
                    if x - off1 < 1 || lim1 - x < 20 || lim2 - y < 20 { continue }
                    var ok = true
                    for t in 0..<20 where old[x + t] != new[y + t] { ok = false; break }
                    if !ok { continue }
                    bestScoreB = score
                    bestB = (x, y)
                }
                if let b = bestB { return (b.x, b.y, false, true) }
            }

            // Cost limit: give up on the minimal answer. With a cap set,
            // the loop stops at the cap: the box's edit distance is over
            // it, so throw instead of returning a best-effort split
            // (decision 0003).
            if cost >= costLimit {
                if let cap = maxEditDistance {
                    throw DiffError.editDistanceExceeded(cap: cap)
                }
                return costLimitFallback(old: old, new: new,
                                         off1: off1, lim1: lim1, off2: off2, lim2: lim2,
                                         getForward: { getForward($0) },
                                         getBackward: { getBackward($0) },
                                         fmin: fmin, fmax: fmax, bmin: bmin, bmax: bmax)
            }
        }

        // Unreachable: the cost limit above guarantees a return.
        return (off1, off2, true, false)
    }

    private static func costLimitFallback<E: Hashable>(
        old: [E], new: [E],
        off1: Int, lim1: Int, off2: Int, lim2: Int,
        getForward: (Int) -> Int, getBackward: (Int) -> Int,
        fmin: Int, fmax: Int, bmin: Int, bmax: Int
    ) -> (i1: Int, i2: Int, minLow: Bool, minHigh: Bool) {
        // Forward: clamp old index to at most lim1; if new index then
        // passes lim2, move along the diagonal to y = lim2.
        var bestF: (x: Int, y: Int)? = nil
        for k in stride(from: fmax, through: fmin, by: -2) {
            let x0 = getForward(k)
            if x0 < 0 { continue }
            var x = x0
            var y = x - k
            if x > lim1 { x = lim1; y = x - k }
            if y > lim2 { y = lim2; x = y + k }
            if bestF == nil || (x + y) > (bestF!.x + bestF!.y) { bestF = (x, y) }
        }
        // Backward: clamp toward the box start.
        var bestB: (x: Int, y: Int)? = nil
        for k in stride(from: bmax, through: bmin, by: -2) {
            let x0 = getBackward(k)
            if x0 == Int.max { continue }
            var x = x0
            var y = x - k
            if x < off1 { x = off1; y = x - k }
            if y < off2 { y = off2; x = y + k }
            if bestB == nil || (x + y) < (bestB!.x + bestB!.y) { bestB = (x, y) }
        }
        guard let f = bestF, let b = bestB else { return (off1, off2, true, false) }
        if (lim1 + lim2) - (b.x + b.y) < (f.x + f.y) - (off1 + off2) {
            return (f.x, f.y, true, false)
        }
        return (b.x, b.y, false, true)
    }
}
