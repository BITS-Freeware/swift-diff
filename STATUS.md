# Status

- **Current milestone:** M3 (Patience and histogram), restarted by the "How to do M3" steps in ROADMAP.md.
- **Last done:** Review of M3 (2026-12-08): the 6 `repeated-lines` fixtures are correct git output; the library lacks git's compaction pass. `Myers.swift` and `Patience.swift` are ports of git's LGPL code and must be rewritten from `docs/spec/git-diff-behavior.md` (decision 0001). `THIRD_PARTY_NOTICES.md` adds the JGit notice for histogram.
- **Next step:** M3 step 1 in ROADMAP "How to do M3": the flags-to-script builder and line preparation, rewritten from the spec.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-08: M3 review: fixtures right, compaction missing; git-derived code to be rewritten from docs/spec (decision 0001).
- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed (package, CI, fixtures, harness); check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check; fixed reference-DP empty-input crash).
- 2026-12-07: M3 patience + histogram committed and pushed (check.sh green; 6 repeated-lines fixtures still failing, listed in expected-failures.txt).
- 2026-12-06: M2 done and pushed (xdiff port + normalization; unified/context renderers; all Myers+GNU fixtures byte-for-byte; expected-failures shrunk to histogram/patience).
