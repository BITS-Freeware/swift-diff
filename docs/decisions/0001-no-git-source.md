# 0001: No code derived from git's LGPL diff code

## Context

swift-diff is MIT licensed. `Myers.swift` and `Patience.swift` were written
as line-by-line ports of git's `xdiff` (`xdiffi.c`, `xprepare.c`,
`xpatience.c`), and M3 was about to port git's compaction pass as well. That
code is under the LGPL-2.1, so a port of it can't be published under MIT.
`Histogram.swift` ports JGit's histogram diff, which is under the Eclipse
Distribution License (BSD-3-Clause); that is compatible with MIT but needs
its notice. The maintainer decided on 2026-12-08 to keep MIT and rewrite the
LGPL-derived parts rather than relicense.

## Decision

- Code in this repository must not be read from, copied from, or translated
  from git's source. Its behavior comes from three places only: published
  papers (Myers 1986; Bram Cohen's description of patience diff), the
  behavior specification in `docs/spec/git-diff-behavior.md`, and the
  committed git fixtures, which stay the oracle for byte-for-byte output.
- `Myers.swift` and `Patience.swift`, and the parts of other files that came
  from git's code (such as the script builder and the line preparation), are
  rewritten from those sources, and the old files are deleted.
- `Histogram.swift` stays, with the Eclipse Distribution License notice in
  `THIRD_PARTY_NOTICES.md`. It must not be extended from git's LGPL files.
- When the specification and a fixture disagree, the fixture wins, and the
  specification is corrected in prose.

## Consequences

- Until the rewrite lands, the published history contains LGPL-derived code
  under an MIT label; the rewrite is the first step of M3.
- The rewritten code may need a few rounds against the fixtures to match
  git's tie-breaking; the specification spells those choices out to keep that
  short.
