// Myers O(ND) diff with the linear-space refinement (divide and conquer).
//
// Produces a minimal edit script (keep/insert/delete) transforming `old`
// into `new`.
//
// The algorithm is the classic Myers 1986 O(ND) difference algorithm with
// the linear-space refinement: find the middle snake of the shortest edit
// script, then recurse on the two halves. The middle snake is found by
// running the forward and backward O(ND) searches in lockstep until they
// meet on a diagonal.
//
// Forward search: from (0,0) toward (N,M). vF[k] = furthest x on diagonal
// k (x - y = k) reached so far.
//
// Backward search: from (N,M) toward (0,0). It is a forward search on the
// reversed sequences, so it lives in its own diagonal coordinate k' (in
// [-d, d]); vB[k'] holds the furthest reversed-x reached. In original-grid
// coordinates the backward furthest point on diagonal k is at x = N - vB[N-M-k].
//
// The searches meet when, for some diagonal k, the forward point is at or
// past the backward point: vF[k] + vB[N-M-k] >= N. The middle snake starts
// at the backward meeting point and extends forward.
//
// Recursion passes the full arrays plus 0-based index ranges, so the snake
// coordinates from middleSnake (relative to the range start) are directly
// usable without any startIndex arithmetic.

import Foundation

enum Myers {
    /// Compute a minimal edit script transforming `old` into `new`.
    static func editScript<E: Hashable>(old: [E], new: [E]) -> [EditOperation<E>] {
        var ops: [EditOperation<E>] = []
        build(old: old, new: new,
              oldRange: 0 ..< old.count, newRange: 0 ..< new.count,
              into: &ops)
        return ops
    }

    // MARK: - Divide and conquer

    private static func build<E: Hashable>(
        old: [E], new: [E],
        oldRange: Range<Int>, newRange: Range<Int>,
        into ops: inout [EditOperation<E>]
    ) {
        let n = oldRange.count, m = newRange.count
        if n == 0 && m == 0 { return }
        if n == 0 {
            ops.append(.insert(count: m))
            return
        }
        if m == 0 {
            ops.append(.delete(count: n))
            return
        }

        // Find the middle snake. `sx`/`sy` are relative to the range starts;
        // the snake covers old[oldRange.lowerBound + sx ..< + sx + snakeLen]
        // and new[newRange.lowerBound + sy ..< + sy + snakeLen].
        let (sx, sy, snakeLen) = middleSnake(
            old: old, new: new, oldRange: oldRange, newRange: newRange
        )

        let o0 = oldRange.lowerBound, n0 = newRange.lowerBound
        build(old: old, new: new,
              oldRange: o0 ..< o0 + sx, newRange: n0 ..< n0 + sy,
              into: &ops)
        ops.append(.keep(count: snakeLen))
        build(old: old, new: new,
              oldRange: o0 + sx + snakeLen ..< oldRange.upperBound,
              newRange: n0 + sy + snakeLen ..< newRange.upperBound,
              into: &ops)
    }

    // MARK: - Middle snake

    /// Find the middle snake of the shortest edit script for `old[oldRange]`
    /// and `new[newRange]`.
    ///
    /// Returns (x, y, len) where the snake starts at old[oldRange.lowerBound + x],
    /// new[newRange.lowerBound + y] and has length `len`. x and y are relative
    /// to the range starts.
    ///
    /// The forward search runs from (0,0) toward (N,M); the backward search
    /// runs from (N,M) toward (0,0). They are stepped in lockstep over the
    /// edit distance d. The forward V array holds, per diagonal k, the
    /// furthest x reached from the origin. The backward search is a forward
    /// search on the reversed sequences, so it lives in its own diagonal
    /// coordinate k' (in [-d, d]); V'[k'] holds the furthest reversed-x
    /// reached. The two searches meet when, for some diagonal k,
    /// V[k] + V'[N-M-k] >= N: the forward point on diagonal k is at or past
    /// the backward point on the same diagonal. The middle snake starts at
    /// the backward meeting point and extends forward.
    private static func middleSnake<E: Hashable>(
        old: [E], new: [E],
        oldRange: Range<Int>, newRange: Range<Int>
    ) -> (x: Int, y: Int, len: Int) {
        let N = oldRange.count, M = newRange.count
        let o0 = oldRange.lowerBound, n0 = newRange.lowerBound
        let maxD = N + M
        // Diagonals for each search range over [-d, d] at distance d,
        // clipped to the grid [-M, N]. The V-arrays are sized for the full
        // grid so every index stays in bounds.
        let kLo = -M
        let kHi = N
        let offset = -kLo
        let vSize = kHi - kLo + 1

        // Forward V: vF[k] = furthest x on diagonal k from (0,0).
        // Backward V: vB[k'] = furthest reversed-x on diagonal k' from (N,M).
        // Unreached diagonals read as "not reached" (a very negative value)
        // so a predecessor read never yields a too-small x. Only the start
        // diagonal (k = 0) is seeded at d = 0.
        let notReached = -1 << 30
        var vF = [Int](repeating: notReached, count: vSize)
        var vB = [Int](repeating: notReached, count: vSize)
        vF[offset] = 0
        vB[offset] = 0

        var meetK = 0
        var found = false

        for d in 0...maxD {
            // Forward step: over the valid diagonals reachable at distance d,
            // i.e. k in [max(-d, kLo), min(d, kHi)] with parity k ≡ d (mod 2).
            // Start the stride at the first such k whose parity matches d;
            // starting at fLo would step through the wrong parity when fLo is
            // clipped to kLo, and the filter would then drop every diagonal.
            let fLo = max(-d, kLo)
            let fHi = min(d, kHi)
            var fStart = fLo
            if (fStart - d) % 2 != 0 { fStart += 1 }
            for k in stride(from: fStart, through: fHi, by: 2) {
                let idx = offset + k
                var x: Int
                if d == 0 {
                    x = 0  // start at (0,0)
                } else if k == fLo {
                    // Leftmost reachable diagonal: only the down (insert)
                    // predecessor k+1 exists.
                    x = vF[idx + 1]
                } else if k == fHi {
                    // Rightmost reachable diagonal: only the right (delete)
                    // predecessor k-1 exists.
                    x = vF[idx - 1] + 1
                } else {
                    // Interior: take the furthest of the down and right
                    // predecessors.
                    let down = vF[idx + 1]
                    let right = vF[idx - 1] + 1
                    x = down >= right ? down : right
                }
                var y = x - k
                while x < N && y < M && old[o0 + x] == new[n0 + y] {
                    x += 1
                    y += 1
                }
                vF[idx] = x
            }

            // Backward step: a forward search on the reversed sequences. It
            // lives on the reversed diagonal k' = N - M - k, where k is the
            // original diagonal. The reversed grid has the same dimensions
            // (N x M), so k' ranges over the same clipped bounds. A backward
            // move in the original grid is a forward move in the reversed
            // grid. vB[k'] holds the furthest reversed-x reached on the
            // reversed diagonal k'.
            let bLo = max(-d, kLo)
            let bHi = min(d, kHi)
            var bStart = bLo
            if (bStart - d) % 2 != 0 { bStart += 1 }
            for kp in stride(from: bStart, through: bHi, by: 2) {
                let idx = offset + kp
                var x: Int
                if d == 0 {
                    x = 0  // start at (0,0) in the reversed grid
                } else if kp == bLo {
                    x = vB[idx + 1]
                } else if kp == bHi {
                    x = vB[idx - 1] + 1
                } else {
                    let down = vB[idx + 1]
                    let right = vB[idx - 1] + 1
                    x = down >= right ? down : right
                }
                var y = x - kp
                // Extend the reversed snake: compare from the far end.
                while x < N && y < M
                    && old[o0 + (N - 1 - x)] == new[n0 + (M - 1 - y)]
                {
                    x += 1
                    y += 1
                }
                vB[idx] = x
            }

            // Check for a meeting. The V values persist across steps, so a
            // diagonal reached at an earlier step is still valid here. Scan
            // every grid diagonal: the forward point on diagonal k is at or
            // past the backward point when vF[k] + vB[N-M-k] >= N. The scan
            // must visit ALL diagonals (not just one parity): the meeting
            // diagonal can have either parity, so a by-2 stride from kLo
            // would skip it whenever kLo's parity differs from the meeting
            // diagonal's.
            for k in kLo...kHi {
                let idx = offset + k
                let idxB = offset + (N - M - k)
                if vF[idx] + vB[idxB] >= N {
                    // Compute the meeting point and snake length inline so
                    // we can skip degenerate meetings. An empty snake at
                    // (0,0) or (N,M) makes one recursion the full input,
                    // causing infinite recursion.
                    let sx = N - vB[idxB]
                    let sy = sx - k
                    if sx < 0 || sx > N || sy < 0 || sy > M { continue }
                    var len = 0
                    while sx + len < N && sy + len < M
                        && old[o0 + sx + len] == new[n0 + sy + len] {
                        len += 1
                    }
                    if len == 0 && (sx == 0 && sy == 0) { continue }
                    if len == 0 && (sx == N && sy == M) { continue }
                    meetK = k
                    found = true
                    break
                }
            }
            if found { break }
        }

        // The middle snake starts at the backward meeting point on diagonal
        // meetK and extends forward as long as elements match.
        // The backward furthest point on diagonal k in original coordinates
        // is x = N - vB[N-M-k].
        let idxB = offset + (N - M - meetK)
        let sx = N - vB[idxB]
        let sy = sx - meetK
        var len = 0
        while sx + len < N && sy + len < M && old[o0 + sx + len] == new[n0 + sy + len] {
            len += 1
        }
        return (sx, sy, len)
    }
}
