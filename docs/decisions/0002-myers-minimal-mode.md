# 0002: Myers follows git by default and has a minimal mode

## Context

M1 checks that Myers finds the minimal number of edits on 10,000 random
pairs. M3 asks for Myers to match git byte for byte. These goals conflict:
git's default Myers discards some repeated lines before its search
(spec section 2, step 3), and on about one pair in 2,500 that costs it a
match. The rewrite in M3 step 2 followed the spec, so it failed the M1 test
on 5 pairs. It also reported one pair (pair A) where it seemed to disagree
with git.

A separate model of spec sections 2 and 3 was run against git 2.43 on 12,600
random pairs like the M1 test's. Its changed-line count matched git on every
pair, including the pairs where git is not minimal. So the specification is
right, git's default Myers is not always minimal, and a mismatch with git on a
pair such as pair A points to a slip in the implementation, not in the rule.

## Decision

- Default mode follows git (spec sections 2 and 3). That is what every git
  fixture needs.
- Minimal mode (spec section 3b) always finds the fewest changed lines, like
  `git diff --minimal` in recent git versions. It is a `minimal: Bool = false`
  parameter on `Diff.editScript`.
- The M1 minimality property runs in minimal mode. A new test checks both
  modes against `Tests/Fixtures/myers-counts.json`, which
  `scripts/gen-myers-counts.py` generated with git. That file holds git's
  changed-line count and the minimum for 1,008 pairs, including the 8 pairs
  in a 20,000-pair search where git is not minimal.
- Neither test may be weakened or listed as an expected failure.

## Consequences

- M1's property now says which mode is minimal. The test keeps its 10,000
  pairs and its reference implementation.
- The count file checks preparation and search before compaction exists,
  because the number of changed lines does not depend on where git slides
  them.
- The counts came from git 2.43. Regenerate them with the same git as the
  other fixtures when that git is at hand, and treat any count that moves
  as a change in git to describe in the spec.
