import Testing
import Foundation
@testable import Diff

@Suite("Fixture conformance")
struct FixtureTests {
    /// Run every fixture and assert that the set of failing cases exactly
    /// matches the expected-failures list. This enforces two things:
    ///   - no case fails silently (every failure is listed), and
    ///   - no listed case has started passing (the list only shrinks).
    @Test func fixturesMatchExpected() {
        let results = FixtureHarness.runAll()
        #expect(!results.isEmpty, "no fixtures were loaded; check the bundle resource")

        let expected = FixtureHarness.expectedFailures()
        var failures: [String] = []

        for r in results {
            let key = FixtureHarness.key(r)
            if r.passed {
                if expected.contains(key) {
                    failures.append("\(key) is listed in expected-failures.txt but now passes; remove it")
                }
            } else {
                if !expected.contains(key) {
                    failures.append("\(key) failed but is not listed in expected-failures.txt (\(r.reason))")
                }
            }
        }

        #expect(
            failures.isEmpty,
            #"""
            fixture conformance mismatch:
            \#(failures.joined(separator: "\n"))
            """#
        )
    }

    /// The library must not crash on any fixture input, even while the output
    /// is not yet implemented.
    @Test func libraryDoesNotCrashOnAnyFixture() {
        for caseName in FixtureHarness.caseNames() {
            guard let old = FixtureHarness.read(caseName, "old.txt"),
                  let new = FixtureHarness.read(caseName, "new.txt")
            else { continue }
            for c in FixtureHarness.cases(for: caseName) {
                _ = try? c.produce(old, new)
            }
        }
    }
}

@Suite("API surface")
struct APITests {
    @Test func tokenizerSplitsLinesKeepingTerminators() {
        let t = LineTokenizer()
        #expect(t.tokenize("a\nb\n") == ["a\n", "b\n"])
        #expect(t.tokenize("a\nb") == ["a\n", "b"])
        #expect(t.tokenize("") == [])
    }

    @Test func unifiedIsImplemented() throws {
        // M2: the API is implemented and returns a unified diff.
        let out = try Diff.unified(old: "a\n", new: "b\n", context: 3,
                                   algorithm: .myers,
                                   oldName: "old.txt", newName: "new.txt")
        #expect(out.contains("--- a/old.txt"))
        #expect(out.contains("+++ b/new.txt"))
        #expect(out.contains("-a"))
        #expect(out.contains("+b"))
    }
}
