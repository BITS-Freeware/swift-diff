// Myers diff — spec §2, §3 and §3b — written in our own words. Not a port
// of git's LGPL code (decision 0001). Default mode follows git exactly
// (spec §3). Minimal mode (spec §3b) makes the limit infinite and starts
// the top-level search with needMin = true, so steps 5 and 6 never run.
import Foundation

enum Myers {
    /// Compute an edit script transforming `old` into `new`.
    /// `minimal` selects spec §3b minimal mode (no investigate lines, the
    /// top-level search always needs the minimum).
    /// Flags (changed1, changed2) for `old`/`new` — the §2 preparation plus
    /// the §3 search. Shared by `editScript` and the patience fallback (spec
    /// §4 step 4: run the Myers path on this range, as if the range were
    /// two whole files).
    static func flags<E: Hashable>(old: [E], new: [E], minimal: Bool = false,
                                   maxEditDistance: Int? = nil) throws -> ([Bool], [Bool]) {
        let n = old.count, m = new.count
        let (rank0, rank1) = globalRank(old: old, new: new)
        let prep = LinePreparation<E>.prepare(old: old, new: new, rank0: rank0, rank1: rank1,
                                              minimal: minimal)

        // Mark middle-region lines not kept as changed.
        var changed1 = [Bool](repeating: false, count: n)
        var changed2 = [Bool](repeating: false, count: m)
        let keptOldSet = Set(prep.oldKept)
        let keptNewSet = Set(prep.newKept)
        for i in prep.start..<prep.oldEnd where !keptOldSet.contains(i) { changed1[i] = true }
        for j in prep.start..<prep.newEnd where !keptNewSet.contains(j) { changed2[j] = true }

        // The box recursion runs on the kept lines only (spec §2, step 4).
        let keptOld = prep.oldKept
        let keptNew = prep.newKept
        let keptOldSeq = keptOld.map { old[$0] }
        let keptNewSeq = keptNew.map { new[$0] }
        var keptChanged1 = [Bool](repeating: false, count: keptOld.count)
        var keptChanged2 = [Bool](repeating: false, count: keptNew.count)
        do {
            try MyersSearch.rec(old: keptOldSeq, new: keptNewSeq,
                                off1: 0, lim1: keptOldSeq.count, off2: 0, lim2: keptNewSeq.count,
                                changed1: &keptChanged1, changed2: &keptChanged2,
                                needMin: minimal, maxEditDistance: maxEditDistance)
        } catch let DiffError.editDistanceExceeded(cap) {
            throw DiffError.editDistanceExceeded(cap: cap)
        }

        // Map kept-index flags back to absolute line numbers.
        for (t, i) in keptOld.enumerated() where keptChanged1[t] { changed1[i] = true }
        for (t, j) in keptNew.enumerated() where keptChanged2[t] { changed2[j] = true }
        return (changed1, changed2)
    }

    /// Compute an edit script transforming `old` into `new`.
    /// `minimal` selects spec §3b minimal mode (no investigate lines, the
    /// top-level search always needs the minimum).
    static func editScript<E: Hashable>(old: [E], new: [E], minimal: Bool = false,
                                        maxEditDistance: Int? = nil) throws -> [EditOperation<E>] {
        let (changed1, changed2) = try flags(old: old, new: new, minimal: minimal,
                                             maxEditDistance: maxEditDistance)
        return ScriptBuilder.buildScript(changed1: changed1, changed2: changed2,
                                         old: old, new: new)
    }

}

/// First-seen order rank over the union of `old` and `new`, matching git's
/// `minimal_perfect_hash`: one shared classifier is used across both files,
/// so `rank(old[i]) == rank(new[j])` iff `old[i] == new[j]`.
func globalRank<E: Hashable>(old: [E], new: [E]) -> ([Int], [Int]) {
    var ranks = [E: Int]()
    var next = 0
    func rank(of value: E) -> Int {
        if let r = ranks[value] { return r }
        ranks[value] = next
        next += 1
        return ranks[value]!
    }
    return (old.map { rank(of: $0) }, new.map { rank(of: $0) })
}
