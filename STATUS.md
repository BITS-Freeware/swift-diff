# Status

- **Current milestone:** M3 (Patience and histogram) — implemented, repeated-lines fixtures still failing
- **Last done:** M3 patience and histogram implementations committed (2026-12-07): Patience port of git's xpatience.c and histogram port of git's xhistogram.c, wired into Diff API and renderers; expected-failures shrunk to the 6 repeated-lines cases (patience/histogram anchor differently than Myers there). check.sh green. Remaining: make repeated-lines fixtures match byte-for-byte.
- **Last done (M2):** M2 unified and context output (2026-12-06): hunk model with git's compaction/slider heuristics, unified (git + GNU styles) and context (GNU) renderers, git/GNU file headers, `\ No newline at end of file`, CRLF handling. Also ported Myers to git's xdiff so the edit script matches git's line choices. Done-when met: every Myers and GNU unified/context fixture matches byte for byte (verified 21/21 against real `git diff --diff-algorithm=myers`), `expected-failures.txt` now lists only histogram/patience (M3).
- **Next step:** M3: implement patience diff and git's histogram diff, each falling back as git does (patience falls back to Myers; histogram falls back to Myers). Done when every patience and histogram fixture matches byte for byte.
- **Blocked on:** nothing.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-04: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-04: M0 committed and pushed (package, CI, fixtures, harness); check.sh green locally.
- 2026-12-05: M1 done and pushed (Myers edit script + reference DP; 10,000-pair seeded property test with apply check; fixed reference-DP empty-input crash).
- 2026-12-07: M3 patience + histogram committed and pushed (check.sh green; 6 repeated-lines fixtures still failing, listed in expected-failures.txt).
- 2026-12-06: M2 done and pushed (xdiff port + normalization; unified/context renderers; all Myers+GNU fixtures byte-for-byte; expected-failures shrunk to histogram/patience).
