// Patience diff, a faithful port of git's xdiff `xpatience.c`.
//
// Patience recursively finds the longest common sequence of *unique* lines
// (lines that appear exactly once in each file within the current range),
// anchors on that sequence, and recurses on the sub-ranges between the
// anchors. When a range has no unique common line it falls back to the
// classic Myers diff (git's `fall_back_to_classic_diff` -> `xdl_fall_back_diff`).
//
// Like git, the recursion marks which lines are "changed" (deleted or
// inserted) directly in the shared changed-flag arrays; the kept lines are
// the unmarked ones. `Myers.buildScript` then reconstructs the script the
// way git's `xdl_build_script` does, so the output is byte-for-byte
// identical to `git diff --diff-algorithm=patience`.
//
// Lines are matched by their global rank (`globalRank`), which equals
// git's `minimal_perfect_hash`: `rank(old[i]) == rank(new[j])` iff
// `old[i] == new[j]`.

import Foundation

enum Patience {
    /// Compute the patience edit script transforming `old` into `new`.
    static func editScript<E: Hashable>(old: [E], new: [E]) -> [EditOperation<E>] {
        let n = old.count, m = new.count
        let (r1, r2) = globalRank(old: old, new: new)
        let size = n + m + 3
        var kvdf = [Int](repeating: -1, count: size)
        var kvdb = [Int](repeating: Int.max, count: size)
        var changed1 = [Bool](repeating: false, count: n)
        var changed2 = [Bool](repeating: false, count: m)
        rec(old: old, new: new, r1: r1, r2: r2,
            line1: 1, count1: n, line2: 1, count2: m,
            kvdf: &kvdf, kvdb: &kvdb, changed1: &changed1, changed2: &changed2)
        return ScriptBuilder.buildScript(changed1: changed1, changed2: changed2,
                                 old: old, new: new)
    }

    // MARK: - Recursion (patience_diff)

    /// `line1`/`line2` are 1-based (git convention); `count1`/`count2` are
    /// the number of lines in each range. Writes into the shared changed
    /// arrays at absolute (0-based) indices.
    private static func rec<E: Hashable>(
        old: [E], new: [E], r1: [Int], r2: [Int],
        line1: Int, count1: Int, line2: Int, count2: Int,
        kvdf: inout [Int], kvdb: inout [Int],
        changed1: inout [Bool], changed2: inout [Bool]
    ) {
        // Trivial case: one side is empty -> the rest of the other is all
        // changed. (0-based: old[line1-1 ..< line1-1+count1])
        if count1 == 0 {
            for i in (line2 - 1)..<line2 - 1 + count2 { changed2[i] = true }
            return
        }
        if count2 == 0 {
            for i in (line1 - 1)..<line1 - 1 + count1 { changed1[i] = true }
            return
        }

        // fill_hashmap: build the unique-line map for this range.
        let map = HashMap(r1: r1, r2: r2, line1: line1, count1: count1,
                          line2: line2, count2: count2)

        // No matching lines at all -> everything is changed.
        if !map.hasMatches {
            for i in (line1 - 1)..<line1 - 1 + count1 { changed1[i] = true }
            for i in (line2 - 1)..<line2 - 1 + count2 { changed2[i] = true }
            return
        }

        // find_longest_common_sequence: the longest common sequence of
        // unique lines, as a linked list ordered by line1.
        if let first = map.longestCommonSequence() {
            walkCommonSequence(old: old, new: new, r1: r1, r2: r2,
                               map: map, first: first,
                               line1: line1, count1: count1,
                               line2: line2, count2: count2,
                               kvdf: &kvdf, kvdb: &kvdb,
                               changed1: &changed1, changed2: &changed2)
        } else {
            // fall_back_to_classic_diff: a fresh Myers on this range.
            Myers.rec(old: old, new: new,
                      off1: line1 - 1, lim1: line1 - 1 + count1,
                      off2: line2 - 1, lim2: line2 - 1 + count2,
                      kvdf: &kvdf, kvdb: &kvdb,
                      changed1: &changed1, changed2: &changed2)
        }
    }

    // MARK: - Walking the common sequence (walk_common_sequence)

    private static func walkCommonSequence<E: Hashable>(
        old: [E], new: [E], r1: [Int], r2: [Int],
        map: HashMap, first: HashMap.Entry,
        line1: Int, count1: Int, line2: Int, count2: Int,
        kvdf: inout [Int], kvdb: inout [Int],
        changed1: inout [Bool], changed2: inout [Bool]
    ) {
        let end1 = line1 + count1, end2 = line2 + count2
        var cur: HashMap.Entry? = first
        var l1 = line1, l2 = line2
        while true {
            // Try to grow the line ranges of common lines.
            var next1: Int, next2: Int
            if let c = cur {
                next1 = c.line1
                next2 = c.line2
                while next1 > l1 && next2 > l2 && match(r1, r2, next1 - 1, next2 - 1) {
                    next1 -= 1; next2 -= 1
                }
            } else {
                next1 = end1
                next2 = end2
            }
            while l1 < next1 && l2 < next2 && match(r1, r2, l1, l2) {
                l1 += 1; l2 += 1
            }

            // Recurse on the range before the next common line.
            if next1 > l1 || next2 > l2 {
                rec(old: old, new: new, r1: r1, r2: r2,
                    line1: l1, count1: next1 - l1,
                    line2: l2, count2: next2 - l2,
                    kvdf: &kvdf, kvdb: &kvdb,
                    changed1: &changed1, changed2: &changed2)
            }

            if cur == nil { return }

            // Skip over runs of consecutive common lines.
            while let n = cur?.next,
                  n.line1 == cur!.line1 + 1 && n.line2 == cur!.line2 + 1 {
                cur = n
            }
            l1 = cur!.line1 + 1
            l2 = cur!.line2 + 1
            cur = cur?.next
        }
    }

    // match(map, line1, line2): the two 1-based lines have the same rank.
    private static func match(_ r1: [Int], _ r2: [Int], _ line1: Int, _ line2: Int) -> Bool {
        r1[line1 - 1] == r2[line2 - 1]
    }
}

// MARK: - Unique-line hashmap (fill_hashmap + find_longest_common_sequence)

extension Patience {
    /// The unique-line hashmap for a range, mirroring git's `struct hashmap`.
    ///
    /// `line1`/`line2` are 1-based; `count1`/`count2` the range sizes. A
    /// line is "unique" when it appears exactly once in each file within the
    /// range; such lines are the anchors patience recurses on.
    struct HashMap {
        /// A unique-line anchor, mirroring git's `struct hashmap_entry`.
        ///
        /// A reference type so the linked-list `next`/`previous` pointers are
        /// shared, exactly as git's heap-allocated entries are.
        final class Entry {
            var line1: Int
            var line2: Int
            var rank: Int
            var next: Entry?
            var previous: Entry?
            init(line1: Int, line2: Int, rank: Int) {
                self.line1 = line1
                self.line2 = line2
                self.rank = rank
            }
        }

        let r1: [Int]
        let r2: [Int]
        var hasMatches = false
        var first: Entry?
        var last: Entry?
        var nr = 0
        // Open-addressing table, indexed by (rank << 1) % alloc, exactly as
        // git's insert_record does. alloc = count1 * 2.
        var entries: [Entry?]

        init(r1: [Int], r2: [Int], line1: Int, count1: Int,
             line2: Int, count2: Int) {
            self.r1 = r1
            self.r2 = r2
            let alloc = count1 * 2
            self.entries = [Entry?](repeating: nil, count: alloc)
            // First pass: insert lines from the first file.
            for i in 0..<count1 { insert(line: line1 + i, pass: 1) }
            // Second pass: search for matches in the second file.
            for j in 0..<count2 { insert(line: line2 + j, pass: 2) }
        }

        // insert_record: pass 1 = first file, pass 2 = second file.
        // NON_UNIQUE marks a line that is not unique in either file (git's
        // ULONG_MAX sentinel); 0 means "not yet matched in pass 2".
        private static let nonUnique = Int.max

        private mutating func insert(line: Int, pass: Int) {
            let rank = pass == 1 ? r1[line - 1] : r2[line - 1]
            var index = (rank << 1) % entries.count
            while let e = entries[index] {
                if e.rank != rank {
                    index += 1
                    if index >= entries.count { index = 0 }
                    continue
                }
                if pass == 2 { hasMatches = true }
                // Mutate the existing entry in place, exactly as git does:
                // a line is an anchor only if it is unique in both files.
                if pass == 1 || e.line2 != 0 {
                    e.line2 = Self.nonUnique
                } else {
                    e.line2 = line
                }
                return
            }
            if pass == 2 { return }
            // New entry from the first file.
            let entry = Entry(line1: line, line2: 0, rank: rank)
            entries[index] = entry
            if first == nil { first = entry }
            if let last {
                last.next = entry
                entry.previous = last
            }
            last = entry
            nr += 1
        }

        // find_longest_common_sequence: the longest common sequence of
        // unique lines, returned as a linked list ordered by line1.
        func longestCommonSequence() -> Entry? {
            // `sequence[i]` = the entry whose partial sequence of length i+1
            // has the smallest line2. None of the anchor logic here: git's
            // anchors are only for "anchor" lines configured by the caller,
            // and the library never passes them (anchors are git-diff-internal).
            var sequence: [Entry] = []
            var longest = 0
            var anchorI = -1
            var entry = first
            while let e = entry {
                if e.line2 != 0 && e.line2 != Self.nonUnique {
                    let i = (longest == 0 || e.line2 > sequence[longest - 1].line2)
                        ? longest - 1
                        : binarySearch(sequence: sequence, longest: longest, entry: e)
                    e.previous = i < 0 ? nil : sequence[i]
                    var j = i + 1
                    if j <= anchorI {
                        entry = e.next
                        continue
                    }
                    if j >= sequence.count {
                        sequence.append(e)
                    } else {
                        sequence[j] = e
                    }
                    // No anchors: always not an anchor.
                    if j == longest {
                        longest += 1
                    }
                }
                entry = e.next
            }
            if longest == 0 { return nil }
            // Rebuild the linked list from the last element backwards.
            var result = sequence[longest - 1]
            result.next = nil
            while let prev = result.previous {
                prev.next = result
                result = prev
            }
            return result
        }

        // binary_search: the index of the last sequence element with a
        // smaller line2 than `entry.line2`.
        private func binarySearch(sequence: [Entry], longest: Int, entry: Entry) -> Int {
            var left = -1, right = longest
            while left + 1 < right {
                let middle = left + (right - left) / 2
                if sequence[middle].line2 > entry.line2 {
                    right = middle
                } else {
                    left = middle
                }
            }
            return left
        }
    }
}
