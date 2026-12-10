import Testing
import Foundation
@testable import Diff

/// A small, seedable 64-bit PRNG (SplitMix64) so the property tests are
/// reproducible.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

@Suite("Patch application")
struct PatchApplyTests {

    /// Every fixture's expected patch, parsed and applied to the fixture's old
    /// text, must give the fixture's new text. This is the core M4 property:
    /// the patch format round-trips through parse + apply.
    @Test func everyFixturePatchAppliesToOldAndGivesNew() {
        var checked = 0
        for caseName in FixtureHarness.caseNames() {
            guard let old = FixtureHarness.read(caseName, "old.txt"),
                  let new = FixtureHarness.read(caseName, "new.txt")
            else { continue }
            for c in FixtureHarness.cases(for: caseName) {
                // Word-diff outputs are not patches; they cannot be parsed
                // or applied. Skip them.
                if c.file.hasPrefix("git-worddiff-") { continue }
                guard let expected = FixtureHarness.read(caseName, c.file) else { continue }
                if expected.isEmpty { continue }  // no diff, nothing to apply
                checked += 1
                do {
                    let patch = try PatchParser.parse(expected)
                    let applied = try PatchApplier.apply(patch, to: old)
                    #expect(applied == new,
                            "\(caseName)/\(c.file): applying the patch to old did not give new")
                } catch {
                    #expect(false, "\(caseName)/\(c.file): failed to parse or apply: \(error)")
                }
            }
        }
        #expect(checked > 0, "no non-empty fixture patches were checked")
    }

    /// The reverse property on 10,000 seeded random pairs: a diff of (old, new)
    /// applies to old to give new, and its reverse applies to new to give old.
    @Test func reversePropertyOnSeededRandomPairs() {
        let pool = (0..<16).map { "line \($0)" } + ["", "  indented", "tab\tline"]
        let alphas: [DiffAlgorithm] = [.myers, .patience, .histogram]
        var failures = 0
        for i in 0..<10_000 {
            let old = randomText(pool: pool, seed: i)
            let new = randomText(pool: pool, seed: i &+ 1)
            let algo = alphas[i % alphas.count]
            do {
                let patchText = try Diff.unified(old: old, new: new, context: 3,
                                                  algorithm: algo,
                                                  oldName: "old.txt", newName: "new.txt")
                let patch = try PatchParser.parse(patchText)
                let forward = try PatchApplier.apply(patch, to: old)
                #expect(forward == new,
                        "pair \(i) forward: applying the diff to old did not give new")
                let reversed = PatchApplier.reverse(patch)
                let backward = try PatchApplier.apply(reversed, to: new)
                #expect(backward == old,
                        "pair \(i) reverse: applying the reversed diff to new did not give old")
            } catch {
                failures += 1
                #expect(false, "pair \(i) threw: \(error)")
            }
            if failures > 5 { break }  // stop after a handful of failures
        }
    }

    /// A hunk whose stated position is off still applies, because the applier
    /// searches for the hunk's old-side block (offset).
    @Test func appliesWithOffset() throws {
        // The patch says the change is at line 3, but the file has two extra
        // lines at the top, so the hunk is really at line 5.
        let patch = """
        --- a/old.txt
        +++ b/new.txt
        @@ -3,3 +3,3 @@
         context a
        -old line
        +new line
         context b
        """
        let old = """
        extra one
        extra two
        context a
        old line
        context b
        """
        let new = try PatchApplier.apply(patch, to: old)
        #expect(new == """
        extra one
        extra two
        context a
        new line
        context b
        """)
    }

    /// When the context lines do not match exactly, the applier trims context
    /// (fuzz) and still applies the change.
    @Test func appliesWithFuzz() throws {
        // The patch's context lines differ from the file's, but the changed
        // line matches. Fuzz 1 trims one context line from each edge.
        let patch = """
        --- a/old.txt
        +++ b/new.txt
        @@ -2,3 +2,3 @@
         wrong context
        -old line
        +new line
         wrong context
        """
        let old = """
        real top
        real context
        old line
        real context
        real bottom
        """
        let new = try PatchApplier.apply(patch, to: old)
        #expect(new == """
        real top
        real context
        new line
        real context
        real bottom
        """)
    }

    /// A hunk that cannot be found (even with fuzz) is reported as a reject.
    @Test func rejectsUnapplyableHunk() {
        let patch = """
        --- a/old.txt
        +++ b/new.txt
        @@ -1,3 +1,3 @@
         a
        -b
        +c
         d
        """
        let old = "x\ny\nz\n"  // nothing like the hunk's context
        do {
            _ = try PatchApplier.apply(patch, to: old)
            #expect(false, "expected a reject but the patch applied")
        } catch let ApplyError.rejectedHunk(n) {
            #expect(n == 1)
        } catch {
            #expect(false, "expected rejectedHunk but got \(error)")
        }
    }

    /// A patch with no hunks leaves the text unchanged.
    @Test func noHunksLeavesTextUnchanged() throws {
        let patch = try PatchParser.parse("""
        --- a/old.txt
        +++ b/new.txt
        """)
        let out = try PatchApplier.apply(patch, to: "unchanged\n")
        #expect(out == "unchanged\n")
    }

    /// An empty patch (identical files, which `git diff` renders as no output)
    /// parses and applies as a no-op.
    @Test func emptyPatchIsANoOp() throws {
        let patch = try PatchParser.parse("")
        #expect(patch.files.isEmpty)
        let out = try PatchApplier.apply(patch, to: "unchanged\n")
        #expect(out == "unchanged\n")
        // The round trip through Diff.unified holds for identical inputs.
        let text = "a\nb\nc\n"
        let patchText = try Diff.unified(old: text, new: text, context: 3,
                                         algorithm: .myers, oldName: "old.txt",
                                         newName: "new.txt")
        #expect(patchText.isEmpty)
        #expect(try PatchApplier.apply(patchText, to: text) == text)
    }

    /// Malformed patch text is rejected by the parser, not the applier.
    @Test func malformedPatchIsRejected() {
        do {
            _ = try PatchApplier.apply("this is not a patch\n", to: "a\n")
            #expect(false, "expected a parse error")
        } catch is PatchError {
            // expected
        } catch {
            #expect(false, "expected PatchError but got \(error)")
        }
    }

    /// A pure insertion at the start of the file applies.
    @Test func pureInsertionAtStart() throws {
        let patch = """
        --- a/old.txt
        +++ b/new.txt
        @@ -0,0 +1,2 @@
        +first
        +second
        """
        let old = "a\nb\n"
        let new = try PatchApplier.apply(patch, to: old)
        #expect(new == "first\nsecond\na\nb\n")
    }

    /// A pure deletion applies.
    @Test func pureDeletion() throws {
        let patch = """
        --- a/old.txt
        +++ b/new.txt
        @@ -1,4 +1,2 @@
         a
        -b
        -c
         d
        """
        let old = "a\nb\nc\nd\n"
        let new = try PatchApplier.apply(patch, to: old)
        #expect(new == "a\nd\n")
    }

    /// A context-format patch applies the same way as a unified one.
    @Test func contextPatchApplies() throws {
        let patch = """
        *** old.txt	2026-01-01 00:00:00.000000000 -0000
        --- new.txt	2026-01-01 00:00:00.000000000 -0000
        ***************
        *** 1,3 ****
         a
        ! old
         c
        --- 1,3 ----
         a
        ! new
         c
        """
        let old = "a\nold\nc\n"
        let new = try PatchApplier.apply(patch, to: old)
        #expect(new == "a\nnew\nc\n")
    }

    // MARK: - Helpers

    /// Builds a random line-based text from `pool`, seeded so it is
    /// reproducible. Sometimes omits the trailing newline.
    private func randomText(pool: [String], seed: Int) -> String {
        var local = SplitMix64(seed: UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ 0x1234)
        let count = Int(local.next() % 24)
        var lines: [String] = []
        for _ in 0..<count {
            let idx = Int(local.next() % UInt64(pool.count))
            lines.append(pool[idx])
        }
        let body = lines.joined(separator: "\n")
        // ~10% of the time, drop the trailing newline.
        if Int(local.next() % 10) == 0 {
            return body
        }
        return body.isEmpty ? "" : body + "\n"
    }
}
