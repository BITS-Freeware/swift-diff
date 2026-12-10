import Foundation
import Diff

/// The result of comparing one expected fixture output against the library's
/// actual output.
struct FixtureResult {
    /// The case directory name.
    let caseName: String
    /// The expected output file name (without directory).
    let file: String
    /// Whether the actual output matched the expected output byte for byte.
    let passed: Bool
    /// A human-readable reason when it did not pass.
    let reason: String
}

/// Loads every fixture under `Tests/Fixtures` and runs the library against
/// each expected output file.
///
/// The harness never runs git or diff; it only compares the library's output
/// to the committed expected files.
enum FixtureHarness {
    /// A single expected-output file and how to produce the actual output.
    struct Case {
        let file: String
        let produce: (String, String) throws -> String
    }

    /// The root fixtures directory inside the test bundle.
    static var fixturesURL: URL? {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)
    }

    /// All case directory names, sorted, excluding non-directories.
    static func caseNames() -> [String] {
        guard let root = fixturesURL else { return [] }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey]
        ) else { return [] }
        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?
                .isDirectory == true }
            .map(\.lastPathComponent)
            .sorted()
    }

    /// The expected-output files for a case, each paired with the closure that
    /// produces the library's actual output for it.
    static func cases(for caseName: String) -> [Case] {
        guard let root = fixturesURL else { return [] }
        let dir = root.appendingPathComponent(caseName)
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: dir.path) else {
            return []
        }
        return files
            .filter { $0.hasSuffix(".txt") && $0 != "old.txt" && $0 != "new.txt" }
            .sorted()
            .compactMap { name -> Case? in
                guard let produce = interpret(name) else { return nil }
                return Case(file: name) { old, new in
                    try produce(old, new)
                }
            }
    }

    /// Interpret an expected-output file name into the API call that should
    /// reproduce it. Returns nil for names the harness does not understand.
    ///
    /// The fixtures were generated from files named `old.txt` and `new.txt`,
    /// so the API is called with those names.
    static func interpret(_ name: String) -> ((String, String) throws -> String)? {
        // git-unified-<algo>-U<n>.txt
        if name.hasPrefix("git-unified-"), let (algo, n) = parseGitUnified(name) {
            let a = algo
            return { old, new in
                try Diff.unified(old: old, new: new, context: n, algorithm: a,
                                 oldName: "old.txt", newName: "new.txt")
            }
        }
        // gnu-unified-U<n>.txt
        if name.hasPrefix("gnu-unified-"), let n = parseContext(name, prefix: "gnu-unified-U") {
            return { old, new in
                try Diff.unified(old: old, new: new, context: n, algorithm: .gnu,
                                 oldName: "old.txt", newName: "new.txt")
            }
        }
        // gnu-context-C<n>.txt
        if name.hasPrefix("gnu-context-"), let n = parseContext(name, prefix: "gnu-context-C") {
            return { old, new in
                try Diff.context(old: old, new: new, context: n, algorithm: .gnu,
                                 oldName: "old.txt", newName: "new.txt")
            }
        }
        // git-worddiff-plain.txt / git-worddiff-porcelain.txt
        if name == "git-worddiff-plain.txt" {
            return { old, new in
                try Diff.wordDiff(old: old, new: new, format: .plain,
                                  oldName: "old.txt", newName: "new.txt")
            }
        }
        if name == "git-worddiff-porcelain.txt" {
            return { old, new in
                try Diff.wordDiff(old: old, new: new, format: .porcelain,
                                  oldName: "old.txt", newName: "new.txt")
            }
        }
        return nil
    }

    private static func parseGitUnified(
        _ name: String
    ) -> (DiffAlgorithm, Int)? {
        // git-unified-myers-U3.txt
        let rest = String(name.dropFirst("git-unified-".count))
        guard let dash = rest.firstIndex(of: "-"),
              let u = rest.firstIndex(of: "U")
        else { return nil }
        let algoStr = String(rest[rest.startIndex..<dash])
        // numStr is between 'U' and the '.txt' suffix.
        guard let dot = rest.lastIndex(of: ".") else { return nil }
        let numStr = String(rest[rest.index(after: u)..<dot])
        guard let algo = DiffAlgorithm(rawValue: algoStr),
              let n = Int(numStr)
        else { return nil }
        return (algo, n)
    }

    private static func parseContext(_ name: String, prefix: String) -> Int? {
        guard name.hasPrefix(prefix) else { return nil }
        let numStr = String(name.dropFirst(prefix.count).dropLast(".txt".count))
        return Int(numStr)
    }

    /// Read a fixture file's contents as a String.
    static func read(_ caseName: String, _ file: String) -> String? {
        guard let root = fixturesURL else { return nil }
        let url = root.appendingPathComponent(caseName).appendingPathComponent(file)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Run every case and return the results.
    static func runAll() -> [FixtureResult] {
        var results: [FixtureResult] = []
        for caseName in caseNames() {
            guard let old = read(caseName, "old.txt"),
                  let new = read(caseName, "new.txt")
            else { continue }
            for c in cases(for: caseName) {
                guard let expected = read(caseName, c.file) else { continue }
                do {
                    let actual = try c.produce(old, new)
                    if actual == expected {
                        results.append(
                            FixtureResult(caseName: caseName, file: c.file, passed: true, reason: "")
                        )
                    } else {
                        results.append(
                            FixtureResult(caseName: caseName, file: c.file, passed: false, reason: "output differs from expected")
                        )
                    }
                } catch {
                    results.append(
                        FixtureResult(caseName: caseName, file: c.file, passed: false, reason: "threw: \(error)")
                    )
                }
            }
        }
        return results
    }

    /// The expected-failures list, as "<case>/<file>" keys.
    static func expectedFailures() -> Set<String> {
        guard let root = fixturesURL else { return [] }
        let url = root.appendingPathComponent("expected-failures.txt")
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }
        return content
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { line in
                // "<case>/<file>: <reason>" -> "<case>/<file>"
                let colon = line.firstIndex(of: ":") ?? line.endIndex
                return String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            }
            .reduce(into: Set<String>()) { $0.insert($1) }
    }

    static func key(_ r: FixtureResult) -> String { "\(r.caseName)/\(r.file)" }
}
