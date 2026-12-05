// A slow O(N*M) reference dynamic-programming diff, used only in tests to
// verify that the fast Myers implementation produces a minimal edit script.
//
// This is intentionally simple and correct, not fast. It computes the
// Levenshtein-style edit distance (insertions and deletions only, no
// substitutions) and reconstructs one minimal edit script.

import Foundation
import Diff

enum ReferenceDiff {
    /// The minimal number of insertions + deletions to turn `old` into `new`.
    static func editDistance<E: Hashable>(old: [E], new: [E]) -> Int {
        let n = old.count, m = new.count
        // dp[i][j] = edit distance between old[0..<i] and new[0..<j].
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = i }
        for j in 0...m { dp[0][j] = j }
        for i in 1..<(n + 1) {
            for j in 1..<(m + 1) {
                if old[i - 1] == new[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    dp[i][j] = 1 + min(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }
        return dp[n][m]
    }

    /// A minimal edit script from `old` to `new`, via backtracking.
    static func editScript<E: Hashable>(old: [E], new: [E]) -> [EditOperation<E>] {
        let n = old.count, m = new.count
        var dp = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = i }
        for j in 0...m { dp[0][j] = j }
        for i in 1..<(n + 1) {
            for j in 1..<(m + 1) {
                if old[i - 1] == new[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1]
                } else {
                    dp[i][j] = 1 + min(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }
        // Backtrack from (n, m) to (0, 0).
        var ops: [EditOperation<E>] = []
        var i = n, j = m
        while i > 0 || j > 0 {
            if i > 0 && j > 0 && old[i - 1] == new[j - 1] {
                ops.append(.keep(count: 1))
                i -= 1; j -= 1
            } else if j > 0 && (i == 0 || dp[i][j - 1] <= dp[i - 1][j]) {
                ops.append(.insert(count: 1))
                j -= 1
            } else {
                ops.append(.delete(count: 1))
                i -= 1
            }
        }
        ops.reverse()
        // Coalesce adjacent same-kind operations.
        var coalesced: [EditOperation<E>] = []
        for op in ops {
            if let last = coalesced.last, sameKind(last, op) {
                coalesced[coalesced.count - 1] = increment(last)
            } else {
                coalesced.append(op)
            }
        }
        return coalesced
    }

    private static func sameKind<E: Hashable>(
        _ a: EditOperation<E>, _ b: EditOperation<E>
    ) -> Bool {
        switch (a, b) {
        case (.keep, .keep), (.insert, .insert), (.delete, .delete):
            return true
        default:
            return false
        }
    }

    private static func increment<E: Hashable>(
        _ op: EditOperation<E>
    ) -> EditOperation<E> {
        switch op {
        case .keep(let c): return .keep(count: c + 1)
        case .insert(let c): return .insert(count: c + 1)
        case .delete(let c): return .delete(count: c + 1)
        }
    }
}
