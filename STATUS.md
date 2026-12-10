# Status

- **Current milestone:** M8 (close the gaps, 0.1.1). Linear preparation and compaction, the scaling test, the edit-distance cap, and the 0.1.1 CHANGELOG entry are all done and green; the tag is the last step.
- **Last done:** M8 — line preparation and compaction are linear (spec §2/§6); scaling test in check.sh (fails at 12.7x before, passes at 3.5-5x now); `maxEditDistance` cap with decision 0003 and tests; docs/PERF.md records the new 100k-line times next to git's; 93 tests green, check.sh OK.
- **Next step:** commit, push, confirm CI green on both platforms, tag v0.1.1, and list "Move to BITS-Freeware" under Needs the Maintainer.
- **Blocked on:** nothing.

## Needs the Maintainer

- Move to BITS-Freeware when ready.

## Log

- 2026-12-10: M8 done — linear preparation + compaction, scaling test, edit-distance cap (decision 0003), PERF.md updated; 93 tests green; check.sh OK; pushed b6926ea; CI green on ubuntu and macos; tag v0.1.1 pushed.
- 2026-12-10: M8 added after a review of 0.1.0; word-diff fixture test added.
- 2026-12-10: M7 done — README API guide, CHANGELOG.md, verified examples, tag v0.1.0 pushed; 86 tests green; pushed 449e1cb.
- 2026-12-10: M6 done — DiffBench (100k lines, 1%/30% changes, all algorithms), docs/PERF.md, quick mode in check.sh; 80 tests green; pushed c966d8f.
- 2026-12-10: M5 done — word diff (plain + porcelain) matching git byte for byte; pairing rules reverse-engineered from probes; fixtures generated for every case; 80 tests green; pushed a28bc4e.

- 2026-12-10: M4 done — patch applier (offset/fuzz/reject/reverse) + parser fixes (scalar terminators for CRLF, GNU-context `\ No newline` markers, context-anchored rebuild, empty-patch no-op); every fixture patch applies to old and gives new, reverse property holds for 10,000 seeded pairs; 69 tests green; pushed 89bbc9e.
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
