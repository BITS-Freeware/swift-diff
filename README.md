# swift-diff

Text diffs for Swift: Myers, patience, and histogram diff over lines, words, or any `Equatable` sequence, unified and context diff output, word diff (plain and porcelain), and a patch parser and applier with fuzz and offsets. No dependencies. Works on macOS, iOS, and Linux.

License: MIT. The histogram diff follows JGit's (Eclipse Distribution License); see `THIRD_PARTY_NOTICES.md`.

## Install

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/BITS-Freeware/swift-diff.git", from: "0.1.1"),
],
targets: [
    .target(name: "MyTarget", dependencies: [
        .product(name: "Diff", package: "swift-diff"),
    ]),
]
```

## Usage

### Line diff

```swift
import Diff

let script = try Diff.editScript(
    old: ["a\n", "b\n", "c\n"],
    new: ["a\n", "x\n", "c\n"],
    algorithm: .myers
)
// script.operations contains keep/delete/insert operations.
```

To fail fast on a pathological pair instead of running for a long time,
pass an edit-distance cap; the search throws
`DiffError.editDistanceExceeded` when the distance passes it:

```swift
let script = try Diff.editScript(
    old: oldLines,
    new: newLines,
    algorithm: .myers,
    maxEditDistance: 10_000
)
```

### Unified diff

```swift
let patch = try Diff.unified(
    old: "line one\nline two\n",
    new: "line one\nline changed\n",
    context: 3,
    algorithm: .myers,
    oldName: "a.txt",
    newName: "b.txt"
)
```

The output matches `git diff` and GNU `diff -u` byte for byte, including the `\ No newline at end of file` marker and CRLF files.

### Context diff

```swift
let ctx = try Diff.context(
    old: "a\nb\nc\n",
    new: "a\nx\nc\n",
    context: 3,
    algorithm: .gnu
)
```

### Word diff

```swift
let wordDiff = try Diff.wordDiff(
    old: "the quick brown fox\n",
    new: "the quick red fox\n",
    format: .plain   // or .porcelain
)
// "the quick [-brown-]{+red+} fox\n" for .plain
```

### Patch parsing and applying

```swift
let patch = try PatchParser.parse(patchText)
let result = try PatchApplier.apply(patch, to: originalText)
```

The applier tries an exact match first, then offsets and fuzz (like `patch`). Rejected hunks are reported. Patches can be reversed with `PatchApplier.reverse(patch)`.

## Algorithms

- `.myers` — Myers' O(ND) diff (default).
- `.patience` — patience diff (unique-line anchoring).
- `.histogram` — histogram diff (follows JGit's implementation).
- `.gnu` — GNU diff's default (Myers with GNU's heuristics).

## Performance

See `docs/PERF.md` for benchmark results. The library includes `DiffBench` for reproducing them:

```bash
swift build -c release
.build/release/DiffBench        # full benchmark (100k lines)
.build/release/DiffBench --quick  # quick check (10k lines)
```

## Testing

```bash
bash scripts/check.sh   # build + test + quick benchmark
```

The test suite includes fixture conformance tests that compare the library's output against git's and GNU diff's actual output, byte for byte.

## License

MIT. See `LICENSE`.