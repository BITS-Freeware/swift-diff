import Testing
import Foundation
@testable import Diff

/// M5's Done when line: every fixture's `git diff --word-diff` output, in
/// both plain and porcelain form, matches byte for byte, header included.
@Suite("Word diff fixtures")
struct WordDiffFixtureTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    static var cases: [String] {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return all.filter {
            FileManager.default.fileExists(atPath: root.appendingPathComponent($0)
                .appendingPathComponent("git-worddiff-plain.txt").path)
        }.sorted()
    }

    @Test func everyCaseHasWordDiffFixtures() {
        #expect(Self.cases.count >= 15)
    }

    @Test(arguments: cases)
    func matchesGit(_ name: String) throws {
        let dir = Self.root.appendingPathComponent(name)
        let old = try String(contentsOf: dir.appendingPathComponent("old.txt"), encoding: .utf8)
        let new = try String(contentsOf: dir.appendingPathComponent("new.txt"), encoding: .utf8)
        for (file, format) in [("plain", WordDiffFormat.plain), ("porcelain", .porcelain)] {
            let want = try String(contentsOf: dir.appendingPathComponent("git-worddiff-\(file).txt"), encoding: .utf8)
            let got = try Diff.wordDiff(old: old, new: new, format: format,
                                        oldName: "old.txt", newName: "new.txt")
            #expect(got == want, "\(name) \(file)")
        }
    }
}
