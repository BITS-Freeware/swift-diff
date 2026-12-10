# 0003: The edit-distance cap fails fast with an error

## Context

M6 asks for "a cap option on the edit distance so a pathological input
fails fast or falls back". Without a cap, a pair whose edit distance is
huge (two files with almost nothing in common, tens of thousands of lines
long) makes the Myers search run for a long time before it finishes: the
search costs one pass per unit of edit distance, so the running time grows
with the distance itself, not with the file size.

Two behaviors are possible when the distance passes the cap: fail with an
error, or fall back to a cheaper answer (the existing cost-limit fallback,
which returns a best-effort split).

## Decision

Fail fast with a thrown error: `DiffError.editDistanceExceeded(cap)`.

Reasons:

- A caller who sets a cap wants to know the answer would be expensive, not
  to get a possibly-wrong answer silently. The fallback returns a
  best-effort split that is not the minimal diff, which is surprising for a
  library whose whole job is producing correct diffs.
- git itself has no fallback: `xdiff` runs until it finishes. A cap that
  changes the answer would make the library diverge from git in a way the
  fixtures cannot check.
- The error is easy for a caller to handle: catch it, and either raise the
  cap or use a different algorithm.

The cap applies to the edit distance of the whole diff (the number of
deleted plus inserted lines after compaction), counted during the Myers
search. When the search's cost passes the cap, it throws instead of
continuing. Patience and histogram have their own bounds and are not
capped; the cap is a Myers option.

The default is no cap (`nil`), so existing behavior is unchanged.

## Consequences

- `Diff.editScript` and `Diff.unified`/`Diff.context`/`Diff.wordDiff` grow
  a `maxEditDistance: Int?` parameter (Myers only).
- A pathological pair under a cap throws `DiffError.editDistanceExceeded`
  quickly instead of running for a long time.
- The cap is checked against the search's cost, which is an upper bound on
  the edit distance; a pair whose true distance is under the cap but whose
  search cost exceeds it is not thrown (the search's cost bound is the
  existing `max(256, rootEstimate(...))`, and the cap only lowers it).