# Status

- **Current milestone:** M2 (Unified and context output)
- **Last done:** M1 Myers (2026-12-05): O(ND) linear-space edit script + slow reference DP. Done-when met: minimality holds for 10,000 seeded random pairs and applying every edit script reproduces the new sequence (test passes, 1.04s). Fixed a deterministic crash in the reference DP (`for i in 1...n` traps at n==0; now half-open `1..<(n+1)`).
- **Next step:** M2: build unified and context output from the edit script — hunks with configurable context, git/GNU-exact hunk and file headers, `\ No newline at end of file`, and git's compaction/slider heuristics.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed (package, CI, fixtures, harness); check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check; fixed reference-DP empty-input crash).
