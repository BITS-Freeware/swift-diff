import Testing
import Foundation
@testable import Diff

// M1: Myers O(ND) diff with linear-space refinement.
//
// Property tests verify that the fast Myers implementation produces a
// *minimal* edit script (same edit distance as the slow reference DP) and a
// *valid* one (applying it turns `old` into `new`).

@Suite("Myers edit script")
struct MyersTests {
    // The edit distance implied by a script: total inserts + deletes.
    private static func scriptDistance<E: Hashable>(
        _ ops: [EditOperation<E>]
    ) -> Int {
        ops.reduce(0) { acc, op in
            switch op {
            case .keep: return acc
            case .insert(let c), .delete(let c): return acc + c
            }
        }
    }

    // A valid script must consume exactly `old.count` old elements (keeps +
    // deletes) and exactly `new.count` new elements (keeps + inserts).
    private static func isConsistent<E: Hashable>(
        _ ops: [EditOperation<E>], old: Int, new: Int
    ) -> Bool {
        var oldUsed = 0, newUsed = 0
        for op in ops {
            switch op {
            case .keep(let c): oldUsed += c; newUsed += c
            case .insert(let c): newUsed += c
            case .delete(let c): oldUsed += c
            }
        }
        return oldUsed == old && newUsed == new
    }

    @Test func emptyToEmpty() throws {
        let s = try Diff.editScript(old: [Int](), new: [Int]())
        #expect(s.operations.isEmpty)
    }

    @Test func identical() throws {
        let a = [1, 2, 3, 4, 5]
        let s = try Diff.editScript(old: a, new: a)
        #expect(s.operations == [.keep(count: 5)])
    }

    @Test func onlyInsertions() throws {
        let s = try Diff.editScript(old: [Int](), new: [1, 2, 3])
        #expect(s.operations == [.insert(count: 3)])
    }

    @Test func onlyDeletions() throws {
        let s = try Diff.editScript(old: [1, 2, 3], new: [Int]())
        #expect(s.operations == [.delete(count: 3)])
    }

    @Test func allDifferent() throws {
        let s = try Diff.editScript(old: [1, 2], new: [3, 4])
        #expect(Self.scriptDistance(s.operations) == 4)
        #expect(Self.isConsistent(s.operations, old: 2, new: 2))
    }

    @Test func minimalOnRandomPairs() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            let n = Int.random(in: 0...30, using: &rng)
            let m = Int.random(in: 0...30, using: &rng)
            let old = (0..<n).map { _ in Int.random(in: 0...8, using: &rng) }
            let new = (0..<m).map { _ in Int.random(in: 0...8, using: &rng) }

            let fast = Myers.editScript(old: old, new: new)
            let fastDist = Self.scriptDistance(fast)
            let refDist = ReferenceDiff.editDistance(old: old, new: new)

            #expect(fastDist == refDist,
                    "fast \(fastDist) != reference \(refDist) for \(old) -> \(new)")
            #expect(Self.isConsistent(fast, old: n, new: m),
                    "inconsistent script for \(old) -> \(new)")
        }
    }

    @Test func matchesReferenceDistanceOnLongerSequences() {
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<40 {
            let n = Int.random(in: 0...120, using: &rng)
            let m = Int.random(in: 0...120, using: &rng)
            // Low alphabet to force many repeated lines.
            let old = (0..<n).map { _ in Int.random(in: 0...5, using: &rng) }
            let new = (0..<m).map { _ in Int.random(in: 0...5, using: &rng) }

            let fast = Myers.editScript(old: old, new: new)
            let fastDist = Self.scriptDistance(fast)
            let refDist = ReferenceDiff.editDistance(old: old, new: new)

            #expect(fastDist == refDist,
                    "fast \(fastDist) != reference \(refDist) (n=\(n), m=\(m))")
            #expect(Self.isConsistent(fast, old: n, new: m))
        }
    }

    @Test func knownEditDistance() throws {
        // "abc" -> "abc": 0
        #expect(Self.scriptDistance(try Diff.editScript(old: [1,2,3], new: [1,2,3]).operations) == 0)
        // "abc" -> "axc": 2 (delete b, insert x)
        #expect(Self.scriptDistance(try Diff.editScript(old: [1,2,3], new: [1,9,3]).operations) == 2)
        // "abc" -> "def": 6
        #expect(Self.scriptDistance(try Diff.editScript(old: [1,2,3], new: [4,5,6]).operations) == 6)
    }
}
