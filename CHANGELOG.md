# Changelog

## 0.1.1

Performance and robustness release.

- **Linear line preparation** (spec section 2): occurrence counts now come
  from one table per file built in a single pass, instead of scanning the
  other file once per line. Diffing the 100,000-line benchmark files went
  from about 13.6 s to 0.02 s for Myers, in line with git's 0.018 s.
- **Linear compaction** (spec section 6): the other file's group starts are
  listed once per pass in an array indexed by group number, and this file's
  groups are stepped locally instead of being counted from the top of the
  file.
- **Edit-distance cap**: `Diff.editScript` (and the output functions) take
  a `maxEditDistance` option; a pathological pair over the cap throws
  `DiffError.editDistanceExceeded` instead of running for a long time. See
  `docs/decisions/0003-edit-distance-cap.md`.
- **Scaling test**: `scripts/check.sh` now runs a scaling test that times
  each algorithm on 10,000 and 40,000 lines and fails if the larger run
  takes more than 8 times as long.
- `docs/PERF.md` records the new 100,000-line times next to git's.
- All 400 compaction vectors and every fixture still match git byte for
  byte.

## 0.1.0

Initial release.

- Myers, patience and histogram diff over lines, words, characters, or any `Hashable` sequence.
- Unified and context diff output matching git and GNU diff byte for byte, including `\ No newline at end of file` markers and CRLF files.
- Word diff (plain and porcelain) matching `git diff --word-diff` byte for byte.
- Patch parser (unified and context formats, git extended headers) and applier with exact match, offsets, and fuzz.
- Patch reversal.
- No dependencies. macOS, iOS, and Linux.