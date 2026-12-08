# Status

- **Current milestone:** M3 (Patience and histogram), restarted by the "How to do M3" steps in ROADMAP.md.
- **Last done:** M3 step 1 — spec §5 builder + spec §2 preparation committed in `ScriptBuilder.swift` (f3e3ce9).
- **Next step:** M3 step 2 — rewrite Myers (spec §3) as a new file; delete Myers.swift. **Blocked on a maintainer decision:** see below.
- **Blocked on:** the M3 step 2 minimality-vs-git-faithfulness conflict (below).

## Needs the Maintainer

**A: how to read ROADMAP step 2's "All Myers, GNU, and M1 property tests must still pass".** The spec-faithful rewrite (kept-only search on the kept lines) changes the result on 5 of 10,000 seeded random pairs (pair A 22→26, pair A′ 20→22, pair B′ 15→17, pair C′ 17→19, pair D 12→14 vs reference DP). All Myers/GNU fixtures still pass byte for byte; the 3 git-faithful full-replace pairs (A′, B′, C′) match git's actual output. The rewrite is non-minimal because it is git-faithful, and the property test demands global minimality. Options: (a) keep the spec-faithful rewrite and relax the M1 property test to "no worse than git's full-replace, byte-for-byte on fixtures" (requires changing the M1 done-when, which is maintainer territory); (b) keep the old full-sequence search (which passes the property test) and treat the spec §2 step-4 kept-only search as unshipped; (c) pick a third option. This is a project-design call, and step 2 is blocked until Mahler picks. Uncommitted working tree: `Myers.swift` §3 rewrite (in place), `ScriptBuilder.swift` 4-arg `LinePreparation`, `Histogram.swift`/`Patience.swift` kvdf/kvdb removal. Nothing committed.

## Log

- 2026-12-08: M3 step 2 blocked on maintainer decision (minimality vs git-faithful kept-only search); 5/10000 minimalOnRandomPairs pairs fail only with the uncommitted spec-faithful rewrite; all fixtures still green.
- 2026-12-08: M3 step 1 — spec §5 builder + spec §2 preparation in ScriptBuilder.swift; check.sh green; pushed f3e3ce9.
- 2026-12-08: M3 review: fixtures right, compaction missing; git-derived code to be rewritten from docs/spec (decision 0001).
- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed; check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check).
- 2026-12-07: M3 patience + histogram committed and pushed; 6 repeated-lines fixtures still failing (listed in expected-failures.txt).
- 2026-12-06: M2 done and pushed (xdiff port + normalization; unified/context renderers; all Myers+GNU fixtures byte-for-byte).
