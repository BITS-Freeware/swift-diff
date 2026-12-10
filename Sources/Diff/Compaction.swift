// Compaction pass (spec section 6): after any of the three algorithms, git
// slides each change group to where it "belongs", so the diff lines up the
// way a human expects. This file implements that pass over the changed-line
// flags, written from the behavior spec (docs/spec/git-diff-behavior.md §6);
// not a port of git's code (decision 0001).
//
// It runs twice: first over the old file's flags (the new file is "the other
// file"), then over the new file's flags (the old file is the other file).
//
// STATUS: substep 1 — the test (Tests/DiffTests/CompactionTests.swift) is in
// place and driven by Tests/Fixtures/compaction-vectors.json. This is a
// no-op placeholder so the test compiles and runs; the real pass (indent
// measure, split score, group walk, histogram step 3) lands in substeps 2-5.

import Foundation

enum Compaction {

    /// Slide the change groups of both files into place, in place.
    ///
    /// `changed1`/`changed2` are the changed-line flags for `old`/`new`
    /// (index `i` true means line `i` is deleted/inserted). On return they
    /// hold the compacted flags.
    static func run<E: Hashable>(old: [E], new: [E],
                                 changed1: inout [Bool],
                                 changed2: inout [Bool]) {
        // No-op placeholder (substep 1). The real pass: compactPass over the
        // old file's flags, then over the new file's flags.
        _ = old; _ = new; _ = changed1; _ = changed2
    }
}
