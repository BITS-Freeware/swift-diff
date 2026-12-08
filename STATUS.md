# Status

- **Current milestone:** M3 (Patience and histogram), restarted by the "How to do M3" steps in ROADMAP.md.
- **Last done:** M3 step 1 — spec §5 flags-to-script builder and spec §2 line preparation rewritten in `Sources/Diff/ScriptBuilder.swift` with unit tests in `Tests/DiffTests/ScriptBuilderTests.swift`. Myers, Patience and Histogram all call `ScriptBuilder.buildScript`; the local LGPL-derived `Myers.buildScript` was deleted.
- **Next step:** M3 step 2: rewrite Myers (spec §3) as a new file; delete Myers.swift.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-08: M3 step 1 — spec §5 builder + spec §2 preparation in ScriptBuilder.swift; all three algorithms rewired through it; local buildScript removed; check.sh green.
- 2026-12-08: M3 review: fixtures right, compaction missing; git-derived code to be rewritten from docs/spec (decision 0001).
- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed (package, CI, fixtures, harness); check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check; fixed reference-DP empty-input crash).
- 2026-12-07: M3 patience + histogram committed and pushed (check.sh green; 6 repeated-lines fixtures still failing, listed in expected-failures.txt).
- 2026-12-06: M2 done and pushed (xdiff port + normalization; unified/context renderers; all Myers+GNU fixtures byte-for-byte; expected-failures shrunk to histogram/patience).
