import Diff
import Foundation

// The M6 benchmark: diff two 100,000-line files with 1% and 30% changes,
// in each algorithm. Prints the wall-clock time for each run so the numbers
// can be recorded in docs/PERF.md.
//
// Usage: DiffBench [--quick] [--scale <algo> <lines>]
//   --quick               smaller inputs (10,000 lines) for a fast CI check.
//   --scale <algo> <n>    time one algorithm on n lines, print just the
//                         seconds (used by scripts/scaling-test.sh).

let args = CommandLine.arguments

// --scale mode: print one number and exit.
if let idx = args.firstIndex(of: "--scale"), idx + 2 < args.count {
    let algoName = args[idx + 1]
    let n = Int(args[idx + 2]) ?? 10_000
    guard let algo = DiffAlgorithm(rawValue: algoName) else {
        FileHandle.standardError.write(Data("unknown algorithm: \(algoName)\n".utf8))
        exit(2)
    }
    let oldLines = makeLines(count: n, seed: 42)
    let newLines = mutate(oldLines, rate: 0.01, seed: 123)
    let start = Date()
    _ = try! Diff.editScript(old: oldLines, new: newLines, algorithm: algo)
    let elapsed = Date().timeIntervalSince(start)
    print(String(format: "%.3f", elapsed))
    exit(0)
}

let quick = args.contains("--quick")
let lineCount = quick ? 10_000 : 100_000
let changeRates: [(String, Double)] = [("1%", 0.01), ("30%", 0.30)]

// A deterministic PRNG so the benchmark is reproducible.
struct SplitMix64: RandomNumberGenerator {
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

func makeLines(count: Int, seed: UInt64) -> [String] {
    var rng = SplitMix64(seed: seed)
    let pool = (0..<200).map { "line \($0) content here" }
    return (0..<count).map { _ in pool[Int.random(in: 0..<200, using: &rng)] }
}

func mutate(_ lines: [String], rate: Double, seed: UInt64) -> [String] {
    var rng = SplitMix64(seed: seed)
    var out = lines
    let changeCount = Int(Double(lines.count) * rate)
    for _ in 0..<changeCount {
        let i = Int.random(in: 0..<out.count, using: &rng)
        out[i] = out[i] + " changed"
    }
    return out
}

let oldLines = makeLines(count: lineCount, seed: 42)
var results: [(String, String, Double)] = []

for (rateName, rate) in changeRates {
    let newLines = mutate(oldLines, rate: rate, seed: 123)
    for algo in DiffAlgorithm.allCases {
        let start = Date()
        _ = try! Diff.editScript(old: oldLines, new: newLines, algorithm: algo)
        let elapsed = Date().timeIntervalSince(start)
        results.append((rateName, algo.rawValue, elapsed))
        print(String(format: "%@ %@: %.3f s", rateName, algo.rawValue, elapsed))
    }
}

let md = """
# Performance

Measured on the development machine with `swift build -c release` and
`DiffBench`. Times are wall-clock seconds for one `Diff.editScript` run.

| Change | Algorithm | Time (s) |
|--------|-----------|----------|
"""
let rows = results.map { "| \($0.0) | \($0.1) | \(String(format: "%.3f", $0.2)) |" }
    .joined(separator: "\n")
print(md + "\n" + rows + "\n")