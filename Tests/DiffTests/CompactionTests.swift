import Testing
import Foundation
@testable import Diff

/// Conformance test for the compaction pass (spec section 6), driven by
/// `Tests/Fixtures/compaction-vectors.json`. For each pair it runs an
/// algorithm to get the changed-line flags, runs compaction on those flags,
/// and checks the resulting changed lines equal git's for that algorithm.
///
/// The failing vectors are listed by algorithm below (like
/// `expected-failures.txt`) and the list only shrinks: the test fails if a
/// listed vector still fails differently, or if an unlisted vector fails.
@Suite("Compaction vectors")
struct CompactionVectorsTests {

    // Which algorithms this test checks. Substep 1 starts with Myers only;
    // substep 5 turns on patience, then histogram.
    static let algorithms: [String] = ["myers"]

    // Vectors that still fail, by algorithm: the vector index. The test
    // passes only when the set of actually-failing vectors equals this set.
    // Baseline (no-op compaction): 62 of 400 Myers vectors — the ones where
    // compaction moves something (spec §6 worked-example note). This list
    // shrinks as the real pass lands in substeps 2-4.
    static let expectedFailures: [String: Set<Int>] = [
        "myers": [0, 3, 22, 30, 32, 47, 50, 52, 54, 64, 74, 80, 86, 89, 90,
                  108, 115, 117, 118, 120, 127, 131, 140, 142, 155, 164,
                  173, 176, 195, 197, 200, 202, 209, 215, 220, 225, 237,
                  243, 246, 258, 259, 273, 274, 282, 283, 299, 310, 316,
                  330, 333, 335, 340, 342, 353, 357, 358, 361, 362, 382,
                  386, 389, 392],
    ]

    struct Vector: Decodable {
        let old: [String]
        let new: [String]
        let myers: Side
        let patience: Side
        let histogram: Side
    }

    struct Side: Decodable {
        let old: [Int]
        let new: [Int]
    }

    struct FilePayload: Decodable {
        let vectors: [Vector]
    }

    @Test func compactionMatchesGit() throws {
        let url = Bundle.module.url(forResource: "compaction-vectors",
                                    withExtension: "json",
                                    subdirectory: "Fixtures")
        #expect(url != nil, "compaction-vectors.json not found in test bundle")
        guard let url else { return }
        let payload = try JSONDecoder().decode(FilePayload.self,
                                               from: Data(contentsOf: url))
        var actual: [String: Set<Int>] = [:]
        var details: [String] = []
        for (i, v) in payload.vectors.enumerated() {
            for algo in Self.algorithms {
                let (expOld, expNew) = side(of: v, algo: algo)
                let (gotOld, gotNew) = run(algo: algo, old: v.old, new: v.new)
                if gotOld != expOld || gotNew != expNew {
                    actual[algo, default: []].insert(i)
                    details.append("\(i): \(algo) old \(gotOld) != \(expOld) or new \(gotNew) != \(expNew)")
                }
            }
        }
        // Compare the actual failing set to the listed set, per algorithm.
        var problems: [String] = []
        for algo in Self.algorithms {
            let listed = Self.expectedFailures[algo, default: []]
            let got = actual[algo, default: []]
            if got != listed {
                let missing = got.subtracting(listed) // failing but not listed
                let stale = listed.subtracting(got)    // listed but now passing
                problems.append("\(algo): failing=\(got.sorted()) listed=\(listed.sorted()) missing=\(missing.sorted()) stale=\(stale.sorted())")
            }
        }
        let summary = problems.joined(separator: "\n")
        let head = details.prefix(10).joined(separator: "\n")
        let message = "compaction vector mismatches:\n" + summary
            + (details.isEmpty ? "" : "\nfirst failures:\n" + head)
        #expect(problems.isEmpty, Comment(stringLiteral: message))
    }

    private func side(of v: Vector, algo: String) -> ([Int], [Int]) {
        switch algo {
        case "myers": return (v.myers.old, v.myers.new)
        case "patience": return (v.patience.old, v.patience.new)
        case "histogram": return (v.histogram.old, v.histogram.new)
        default: return ([], [])
        }
    }

    private func run(algo: String, old: [String], new: [String]) -> ([Int], [Int]) {
        var changed1: [Bool]
        var changed2: [Bool]
        switch algo {
        case "myers":
            (changed1, changed2) = Myers.flags(old: old, new: new)
        case "patience":
            (changed1, changed2) = PatienceSearch.flags(old: old, new: new)
        case "histogram":
            (changed1, changed2) = Histogram.flags(old: old, new: new)
        default:
            return ([], [])
        }
        Compaction.run(old: old, new: new, changed1: &changed1, changed2: &changed2)
        return (indices(changed1), indices(changed2))
    }

    private func indices(_ flags: [Bool]) -> [Int] {
        flags.indices.filter { flags[$0] }
    }
}
