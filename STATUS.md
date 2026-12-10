# Status

- **Current milestone:** M3 (Patience and histogram), restarted by the "How to do M3" steps in ROADMAP.md.
- **Last done:** M3 step 4 substep 3 — the compaction group walk (spec §6): one group number `k` in step across both files, slide up/down, `earliestEnd`/`endMatchingOther`, final placement (stay / align with other / indent-heuristic candidate scan); pass runs twice (old then new). 44 of 62 baseline Myers vectors now match git; expected-failures shrunk to 18. 39 tests green, check.sh OK.
- **Next step:** M3 step 4 substep 4 — debug the 18 remaining Myers vectors: print the steps for one failing pair and compare with the spec by hand (don't probe the `repeated-lines` fixtures). Then substep 5: turn on patience, then histogram step 3; remove the six `repeated-lines` lines from `expected-failures.txt`.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing.

## Log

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
