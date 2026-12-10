import Testing
import Diff

/// A deterministic PRNG so the tests are reproducible.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite("Edit-distance cap")
struct EditDistanceCapTests {
    /// A pathological pair: two files of repeated lines (so the line
    /// preparation keeps them) reversed against each other, giving a large
    /// edit distance. Under a cap the search must fail fast with
    /// `editDistanceExceeded` instead of running to completion.
    @Test func pathologicalPairFailsFast() throws {
        var rng = SplitMix64(seed: 3)
        let pool = (0..<100).map { "sym\($0)" }
        let old = (0..<2000).map { _ in pool[Int.random(in: 0..<100, using: &rng)] }
        var new = old
        for i in 0..<1000 { new[i] = old[1999 - i] }
        var threw = false
        do {
            _ = try Diff.editScript(old: old, new: new, algorithm: .myers,
                                    maxEditDistance: 50)
        } catch DiffError.editDistanceExceeded(let cap) {
            threw = true
            #expect(cap == 50)
        }
        #expect(threw, "expected editDistanceExceeded for a pathological pair under a cap")
    }

    /// An ordinary pair under the cap: the diff must complete and be
    /// correct.
    @Test func ordinaryPairUnderCap() throws {
        let old = ["a\n", "b\n", "c\n"]
        let new = ["a\n", "x\n", "c\n"]
        let script = try Diff.editScript(old: old, new: new, algorithm: .myers,
                                         maxEditDistance: 100)
        // The script must transform old into new.
        var result: [String] = []
        var oi = 0
        for op in script.operations {
            switch op {
            case .keep(let c): result += old[oi..<oi + c]; oi += c
            case .insert(let c): result += new[oi..<oi + c]; oi += c
            case .delete: break
            }
        }
        #expect(result == new)
    }

    /// No cap (the default): behavior is unchanged, even for a pair whose
    /// distance is large.
    @Test func noCapUnchanged() throws {
        let old = ["a\n", "b\n"]
        let new = ["x\n", "y\n"]
        let script = try Diff.editScript(old: old, new: new, algorithm: .myers)
        #expect(!script.operations.isEmpty)
    }

    /// A cap above the distance: the diff completes.
    @Test func capAboveDistance() throws {
        let old = ["a\n", "b\n", "c\n"]
        let new = ["a\n", "x\n", "c\n"]
        let script = try Diff.editScript(old: old, new: new, algorithm: .myers,
                                         maxEditDistance: 1000)
        #expect(!script.operations.isEmpty)
    }

    /// The cap applies to the whole diff, not one hunk: a pair whose total
    /// distance is over the cap throws even when part of the file matches.
    @Test func capIsGlobal() throws {
        var rng = SplitMix64(seed: 9)
        let pool = (0..<100).map { "sym\($0)" }
        let old = (0..<2000).map { _ in pool[Int.random(in: 0..<100, using: &rng)] }
        var new = old
        // Reverse the first half: a large distance spread over the file.
        for i in 0..<1000 { new[i] = old[1999 - i] }
        var threw = false
        do {
            _ = try Diff.editScript(old: old, new: new, algorithm: .myers,
                                    maxEditDistance: 100)
        } catch DiffError.editDistanceExceeded {
            threw = true
        }
        #expect(threw, "expected editDistanceExceeded when the total distance is over the cap")
    }
}