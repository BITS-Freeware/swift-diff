import Testing
import Foundation
@testable import Diff

// M1: Myers O(ND) diff with linear-space refinement.
//
// Property tests verify that the fast Myers implementation produces a
// *minimal* edit script (same edit distance as the slow reference DP) and a
// *valid* one (applying it turns `old` into `new`).

// A deterministic RNG so the property tests are reproducible run to run.
// SplitMix64: small, fast, and good enough for test seeding.
struct SeededRNG: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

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

    // Apply an edit script: walk `old` and `new` in lockstep, emitting the
    // kept and inserted elements. A correct script reproduces `new` exactly.
    private static func apply<E: Hashable>(
        _ ops: [EditOperation<E>], old: [E], new: [E]
    ) -> [E] {
        var result: [E] = []
        var j = 0
        for op in ops {
            switch op {
            case .keep(let c):
                result.append(contentsOf: new[j ..< j + c])
                j += c
            case .insert(let c):
                result.append(contentsOf: new[j ..< j + c])
                j += c
            case .delete:
                break
            }
        }
        return result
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

    @Test func minimalOnRandomPairs() throws {
        // M1 "Done when": the minimality property holds for 10,000 seeded
        // random pairs (decision 0002: minimal mode is the one that is
        // minimal), and applying every edit script gives back the new
        // sequence.
        var rng = SeededRNG(seed: 0x5EED_2026_1205)
        for _ in 0..<10_000 {
            let n = Int.random(in: 0...30, using: &rng)
            let m = Int.random(in: 0...30, using: &rng)
            let old = (0..<n).map { _ in Int.random(in: 0...8, using: &rng) }
            let new = (0..<m).map { _ in Int.random(in: 0...8, using: &rng) }

            let fast = try Myers.editScript(old: old, new: new, minimal: true)
            let fastDist = Self.scriptDistance(fast)
            let refDist = ReferenceDiff.editDistance(old: old, new: new)

            #expect(fastDist == refDist,
                    "fast \(fastDist) != reference \(refDist) for \(old) -> \(new)")
            #expect(Self.isConsistent(fast, old: n, new: m),
                    "inconsistent script for \(old) -> \(new)")
            #expect(Self.apply(fast, old: old, new: new) == new,
                    "applying script does not reproduce new for \(old) -> \(new)")
        }
    }

    @Test func matchesReferenceDistanceOnLongerSequences() throws {
        var rng = SeededRNG(seed: 0x5EED_2026_1205)
        for _ in 0..<40 {
            let n = Int.random(in: 0...120, using: &rng)
            let m = Int.random(in: 0...120, using: &rng)
            // Low alphabet to force many repeated lines.
            let old = (0..<n).map { _ in Int.random(in: 0...5, using: &rng) }
            let new = (0..<m).map { _ in Int.random(in: 0...5, using: &rng) }

            let fast = try Myers.editScript(old: old, new: new, minimal: true)
            let fastDist = Self.scriptDistance(fast)
            let refDist = ReferenceDiff.editDistance(old: old, new: new)

            #expect(fastDist == refDist,
                    "fast \(fastDist) != reference \(refDist) (n=\(n), m=\(m))")
            #expect(Self.isConsistent(fast, old: n, new: m))
            #expect(Self.apply(fast, old: old, new: new) == new)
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

@Suite("Myers count vectors")
struct MyersCountVectorsTests {
    @Test func myersCountVectors() throws {
        // Decision 0002: default mode (spec §2+§3) matches git's changed
        // count; minimal mode (spec §3b) matches git's minimum, for every
        // pair in the fixture.
        let url = try #require(
            Bundle.module.url(forResource: "myers-counts", withExtension: "json", subdirectory: "Fixtures"),
            "myers-counts.json not found in the bundle"
        )
        let data = try Data(contentsOf: url)
        struct Pair: Decodable {
            let old: [Int]
            let new: [Int]
            let changed: Int
            let minimal: Int
        }
        struct FilePayload: Decodable {
            let pairs: [Pair]
        }
        let payload = try JSONDecoder().decode(FilePayload.self, from: data)
        var failures: [String] = []
        for (index, pair) in payload.pairs.enumerated() {
            let def = try Myers.editScript(old: pair.old, new: pair.new)
            let defChanged = def.reduce(0) { acc, op in
                switch op {
                case .keep: return acc
                case .insert(let c), .delete(let c): return acc + c
                }
            }
            let min = try Myers.editScript(old: pair.old, new: pair.new, minimal: true)
            let minChanged = min.reduce(0) { acc, op in
                switch op {
                case .keep: return acc
                case .insert(let c), .delete(let c): return acc + c
                }
            }
            if defChanged != pair.changed {
                failures.append("pair \(index): default mode changed \(defChanged), expected \(pair.changed)")
            }
            if minChanged != pair.minimal {
                failures.append("pair \(index): minimal mode changed \(minChanged), expected \(pair.minimal)")
            }
        }
        #expect(failures.isEmpty)
    }
}
