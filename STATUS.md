# Status

- **Current milestone:** M3 (Patience and histogram), restarted by the "How to do M3" steps in ROADMAP.md.
- **Last done:** M3 step 2 — Myers rewritten from spec §3 in a new `MyersSearch.swift` (recursive box search with needMin, good-snake heuristic, cost limit); `Myers.swift` is now the public entry point only; `Diff.editScript` and the internal Myers entry point take `minimal: Bool = false`; `MyersTests.swift` checks every pair in `myers-counts.json` (default == git changed, minimal == git minimal), and the 10,000-pair M1 minimality property now runs in minimal mode. All 21 tests green; `scripts/check.sh` OK.
- **Next step:** M3 step 3 — rewrite patience (spec §4) in a new file, delete `Patience.swift`, fall back via the new Myers path on sub-range.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing.

## Log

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
