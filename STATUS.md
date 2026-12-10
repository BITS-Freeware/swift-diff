# Status

- **Current milestone:** M4 (Patch parsing and applying). M3 is done: compaction (spec §6) is implemented and wired into the main diff path, all 400 compaction vectors match git for myers/patience/histogram, the six `repeated-lines` fixtures pass, and four new slider fixtures pass; `expected-failures.txt` is empty.
- **Last done:** M3 step 5 — slider fixtures (inserted function between two functions with blank lines, indented block added inside another, a repeated line at the start and end of the file, a change next to the file's start and end), generated with `scripts/gen-fixtures.sh`; all pass. M3 step 6 — closed M3 (expected-failures.txt empty). 39 tests green, check.sh OK.
- **Next step:** M4 — parse unified and context patches (including git's extended headers for renames, modes and new or deleted files, read and kept but not acted on), apply them to text with exact matching first, then offsets and fuzz like `patch`, and report rejected hunks; reverse patches. Start with the patch parser.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing.

## Log

- 2026-12-10: M3 done — step 5 slider fixtures (inserted-function, indented-block, repeated-start-end, change-at-boundaries) generated and passing; step 6 closed M3 (expected-failures.txt empty); 39 tests green; pushed 0dcaf66.
- 2026-12-10: M3 step 4 substep 5 — compaction wired into the main diff path (myers/patience/histogram, line-based, not GNU); six repeated-lines fixtures pass and are removed from expected-failures.txt (now empty); vector test checks all three algorithms; 39 tests green; pushed ec508bd.
- 2026-12-10: M3 step 4 substep 4 — repeat the slide cycle until the group's size is stable; all 400 Myers vectors match git; 39 tests green; pushed b8b829d.
- 2026-12-09: M3 step 4 substep 3 — compaction group walk (spec §6); 44/62 Myers vectors now match git; expected-failures shrunk to 18; 39 tests green; pushed e67c400.
- 2026-12-09: M3 step 4 substep 2 — indent measure + split score (spec §6) with 17 unit tests; run still a no-op; 39 tests green; pushed 2444bd6.
- 2026-12-09: M3 step 4 substep 1 — compaction test over the vectors (Myers baseline, 62 expected failures); pushed 2e68e07.
- 2026-12-08: compaction vectors from git (400 pairs, three algorithms), spec §6 group rule and worked example, ROADMAP step 4 split into substeps.
- 2026-12-08: M3 step 3 — patience rewritten from spec §4; fallback uses the new Myers.flags path; patience/histogram fixtures green.
- 2026-12-08: M3 step 2 — MyersSearch rewritten per spec §3/§3b; minimal mode threaded through builder + Myers; count-vectors suite added; M1 property switched to minimal; 21 tests green.
- 2026-12-08: decision 0002 (Myers default follows git; minimal mode for the M1 property); git count vectors added; step 2 unblocked.
- 2026-12-08: M3 step 2 blocked on maintainer decision (minimality vs git-faithful kept-only search); 5/10000 minimalOnRandomPairs pairs fail only with the uncommitted spec-faithful rewrite; all fixtures still green.
- 2026-12-08: M3 step 1 — spec §5 builder + spec §2 preparation in ScriptBuilder.swift; check.sh green; pushed f3e3ce9.
- 2026-12-08: M3 review: fixtures right, compaction missing; git-derived code to be rewritten from docs/spec (decision 0001).
- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed; check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check).
- 2026-12-07: M3 patience + histogram committed and pushed; 6 repeated-lines fixtures still failing (listed in expected-failures.txt).
- 2026-12-06: M2 done and pushed (xdiff port + normalization; unified/context renderers; all Myers+GNU fixtures byte-for-byte).
