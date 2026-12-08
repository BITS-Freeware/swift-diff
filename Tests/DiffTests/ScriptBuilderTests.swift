import Testing
import Foundation
@testable import Diff

// Unit tests for the spec §5 flags-to-script builder and the spec §2 line
// preparation. Both are rewritten from docs/spec/git-diff-behavior.md.
@Suite("Script builder and line preparation")
struct ScriptBuilderTests {
    // MARK: - buildScript

    @Test func emptyScriptForIdenticalFiles() {
        let ops = ScriptBuilder.buildScript(
            changed1: [false, false], changed2: [false, false],
            old: ["a", "b"], new: ["a", "b"])
        #expect(ops == [.keep(count: 2)])
    }

    @Test func allChanged() {
        let ops = ScriptBuilder.buildScript(
            changed1: [true, true], changed2: [true, true],
            old: ["a", "b"], new: ["x", "y"])
        // Raw output (pre-normalize): the walk produces delete-then-insert
        // in reverse order, which normalize() reorders to canonical form.
        #expect(ops == [.insert(count: 2), .delete(count: 2)])
    }

    @Test func deletionsBeforeInsertions() {
        // One changed old line, one changed new line: one change run, delete first.
        let ops = ScriptBuilder.buildScript(
            changed1: [false, true, false],
            changed2: [false, false, true],
            old: ["a", "b", "c"], new: ["a", "b", "x"])
        #expect(ops == [.keep(count: 1), .delete(count: 1), .keep(count: 1), .insert(count: 1)])
    }

    @Test func keepZerosAreNotEmitted() {
        // A changed old-only line with no matching new line produces a
        // delete with no insert.
        let ops = ScriptBuilder.buildScript(
            changed1: [false, true, false],
            changed2: [false, false, false],
            old: ["a", "b", "c"], new: ["a", "c"])
        #expect(ops == [.keep(count: 1), .delete(count: 1), .keep(count: 1)])
    }

    // MARK: - rootEstimate

    @Test func rootEstimateMatchesSpec() {
        #expect(rootEstimate(0) == 1)
        #expect(rootEstimate(1) == 2)
        #expect(rootEstimate(3) == 2)
        #expect(rootEstimate(4) == 4)
        #expect(rootEstimate(15) == 4)
        #expect(rootEstimate(16) == 8)
        #expect(rootEstimate(63) == 8)
        #expect(rootEstimate(1024) == 64)
        #expect(rootEstimate(100_000) == 512)
    }

    // MARK: - prepare

    @Test func prepareTrimsCommonEnds() {
        let old = ["a", "b", "x", "c", "d"]
        let new = ["a", "x", "y", "c", "d"]
        let (rank0, rank1) = globalRank(old: old, new: new)
        let prep = LinePreparation<String>.prepare(old: old, new: new, rank0: rank0, rank1: rank1)
        // Trim start: a matches; trim end: c, d match. Middle old = [b, x]:
        // b appears 0 times in new → discard; x appears once in new (< 2) → keep.
        #expect(prep.oldKept == [2])  // x
        // Middle new = [x, y]: x appears once in old → keep; y appears 0 times → discard.
        #expect(prep.newKept == [1])  // x
    }

    @Test func prepareDiscardsOnlyUniqueLines() {
        // "z" appears only in the old file and is not a repeated line, so it
        // is discarded. "y" appears in both files once and is kept.
        let old = ["a", "z", "y"]
        let new = ["a", "y", "b"]
        let (rank0, rank1) = globalRank(old: old, new: new)
        let prep = LinePreparation<String>.prepare(old: old, new: new, rank0: rank0, rank1: rank1)
        #expect(prep.oldKept == [2])  // only "y"
        #expect(prep.newKept == [1])  // only "y"
    }

    @Test func prepareInvestigatesRepeatedLines() {
        // Both files are "middle": start/end can't trim (r vs y, y vs r).
        // "r" occurs twice in each file; limit is rootEstimate(3)=2, so r
        // lines are "to investigate"; "y" occurs once (< limit) → kept.
        let old = ["r", "r", "y"]
        let new = ["y", "r", "r"]
        let (rank0, rank1) = globalRank(old: old, new: new)
        let prep = LinePreparation<String>.prepare(old: old, new: new, rank0: rank0, rank1: rank1)
        // Both r's kept (d0 == 0 at the left edge of the middle), y kept.
        #expect(prep.oldKept == [0, 1, 2])
        #expect(prep.newKept == [0, 1, 2])
    }
}
