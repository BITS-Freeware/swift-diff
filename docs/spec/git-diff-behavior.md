# How git chooses its diffs: a behavior specification

This document says what `git diff --no-index` does to turn two files into a
list of changed lines, in enough detail to reproduce its output byte for byte.
It was written in our own words, as a description of behavior and not of
code, by a reviewer who did not write this library's code. It is the only
description of git's internals the code here may be built from. Whoever
writes the code must not read, copy, or translate git's source code (git's
diff code is under the LGPL-2.1; this library is MIT). See decision 0001.

When this document and a fixture disagree, the fixture wins: it is real git
output. Record what you learned here, in prose.

Throughout, lines are numbered from 0, ranges are half-open (`[start, end)`),
and "changed" means deleted (in the old file) or inserted (in the new file).

## 1. Lines and equality

A line is its bytes up to and including its newline. The last line of a file
may have no newline, and then it is a different line from the same text with a
newline. Two lines are equal only when their bytes are equal (no whitespace or
case options are in scope).

Every algorithm below produces two arrays of flags, `changedOld` and
`changedNew`, one per line. The edit script is built from the flags alone
(section 5), and before that the compaction pass (section 6) moves the flags.

## 2. Preparation (Myers only)

Patience and histogram skip this section; they see every line.

1. **Trim the ends.** Count the lines that are equal at the start of both
   files, then, among the lines that remain, the lines that are equal at the
   end. Those lines are unchanged and take no further part.
2. **Classify the rest.** For each remaining old line, let `n` be the number
   of times an equal line occurs in the whole new file (not only in the
   trimmed middle). Let `limit` be the rough square root `r(count of old
   lines)`, capped at 1024, where `r(n)` starts at 1 and doubles once for
   every two bits of `n` (shift `n` right by 2 until it is 0, doubling each
   time; so `r(0)=1`, `r(1..3)=2`, `r(4..15)=4`, `r(16..63)=8`). Then:
   - `n == 0`: the line is **discarded** (it cannot match; mark it changed).
   - `n < limit`: the line is **kept** for the Myers search.
   - otherwise it is **to investigate**.
   Do the same for the new lines against the old file, with the limit from
   the count of new lines. Count occurrences with one table per file built in
   a single pass (line to number of occurrences), not by scanning the other
   file once per line, which is quadratic.
3. **Decide the lines to investigate.** For such a line at position `i` in
   its file's middle, look at its neighbors within 100 positions on each side
   (but not past the ends of the middle):
   - Walk backward from `i - 1`. Count discarded lines (`d0`) and lines to
     investigate (`m0`, which starts at 1 to count line `i` itself). Stop at
     the first kept line.
   - If `d0 == 0`, keep line `i`.
   - Walk forward from `i + 1` the same way, counting `d1` and `m1` (`m1`
     starts at 1).
   - If `d1 == 0`, keep line `i`.
   - Otherwise let `d = d0 + d1` and `m = m0 + m1`. Discard line `i` when
     `4 * m < m + d`, and keep it otherwise.
   The decisions use the original classes of the neighbors, not the
   decisions already made.
4. The Myers search runs on the kept lines only, in order, as two shorter
   sequences. A line the search leaves unmatched is marked changed at its
   original position.

## 3. Myers (git's variant)

The search is Myers' linear-space divide and conquer ("An O(ND) Difference
Algorithm and Its Variations", 1986), with these choices.

**Recursion on a box** `old[o1, l1)` × `new[o2, l2)` of the kept sequences,
with a flag `needMin` (false at the top):

1. Skip equal lines at the start of the box, then equal lines at its end.
2. If the old side is empty, mark every new line in the box changed. If the
   new side is empty, mark every old line changed. Done.
3. Otherwise find a split point `(s1, s2)` and two flags `minLow` and
   `minHigh` (below). Recurse on `[o1, s1) × [o2, s2)` with `needMin =
   minLow`, then on `[s1, l1) × [s2, l2)` with `needMin = minHigh`.

**Finding the split.** Diagonal `k = x - y` (old index minus new index). The
forward search starts at `(o1, o2)` on diagonal `fmid = o1 - o2`; the backward
search starts at `(l1, l2)` on `bmid = l1 - l2`. Diagonals are bounded by
`kmin = o1 - l2` and `kmax = l1 - o2`. `odd` is true when `fmid - bmid` is odd.
The forward array holds, per diagonal, the furthest old index reached; the
backward array the smallest old index reached. Each array has one slot of
padding past both ends of its active range, set to "unreachable" (−1 forward,
+∞ backward) when the range grows.

For cost `c = 1, 2, 3, …`:

1. **Grow the forward range** `[fmin, fmax]`: if `fmin > kmin`, extend it
   down by one, else shrink it up by one; if `fmax < kmax`, extend it up by
   one, else shrink it down by one.
2. **Forward pass**, for `k` from `fmax` down to `fmin` in steps of 2: start
   from `forward[k-1] + 1` if `forward[k-1] >= forward[k+1]`, else from
   `forward[k+1]`. Follow equal lines (a "snake") while inside the box. Store
   the end. If the snake was longer than 20 lines, note that a long snake was
   seen in this round. If `odd`, `k` is within the backward range, and
   `backward[k] <= ` the end reached, the split is this end point, with
   `minLow = minHigh = true`.
3. **Grow the backward range** the same way, then the **backward pass**, for
   `k` from `bmax` down to `bmin` in steps of 2: start from `backward[k-1]` if
   `backward[k-1] < backward[k+1]`, else from `backward[k+1] - 1`. Follow
   equal lines backward while inside the box. If the snake was longer than
   20, note it. If not `odd`, `k` is within the forward range, and the point
   reached is `<= forward[k]`, the split is this point, with both flags true.
4. If `needMin`, go to the next cost.
5. **Good-snake heuristic**, only when a long snake was seen this round and
   `c > 256`:
   - Forward: among the forward diagonals (from `fmax` down), score each end
     point `(x, y)` as `(x - o1) + (y - o2) - |k - fmid|`. A diagonal
     qualifies when its score is above `4 * c` and above the best so far, the
     point is at least 20 lines past the box start on both sides and inside
     the box end on both sides, and the 20 lines just before it are equal
     pairs. Take the best; if there is one, split there with `minLow = true,
     minHigh = false`.
   - Otherwise backward: score `(l1 - x) + (l2 - y) - |k - bmid|`, with the
     point strictly after the box start and at least 20 lines before the box
     end on both sides, and the 20 lines starting at it equal pairs. If there
     is one, split there with `minLow = false, minHigh = true`.
6. **Cost limit.** When `c` reaches `maxCost`, give up on a minimal answer:
   - For each forward diagonal, clamp its point into the box (old index at
     most `l1`; if the new index then passes `l2`, move along the diagonal to
     `y = l2`) and keep the one with the largest `x + y`.
   - For each backward diagonal, clamp likewise toward `(o1, o2)` and keep the
     one with the smallest `x + y`.
   - If `(l1 + l2) - bestBackward < bestForward - (o1 + o2)`, split at the
     forward point with `minLow = true, minHigh = false`; otherwise at the
     backward point with `minLow = false, minHigh = true`.

`maxCost` is `r(n1 + n2 + 3)` with `r` from section 2, where `n1` and `n2` are
the numbers of kept lines, but never less than 256.

### 3a. git's default Myers is not always minimal

Sections 2 and 3 are what git does by default, and they do not always find
the fewest changed lines. Step 3 of section 2 can discard a line that the
minimal answer would keep. On short random inputs this happens about once in
2,500 pairs. For example, old `0 6 4 2 2 2 0 1 2 2 3 3 7 3` and new
`6 6 0 4 8 4 0 6 8 0 4 8 0` (one number per line) give 21 changed lines in
git, but 19 is the minimum.

### 3b. Minimal mode

Minimal mode always finds the fewest changed lines:
- In section 2, the limit is infinite, so no line is "to investigate". Lines
  that occur nowhere in the other file are still discarded, which never costs
  a match.
- In section 3, the top-level call starts with `needMin` true, so steps 5 and
  6 never run.

`Tests/Fixtures/myers-counts.json` records git's changed-line count
(`changed`) and the minimum (`minimal`) for 1,008 random pairs. It includes
every pair found in a 20,000-pair search where the two differ. Both modes,
written from sections 2, 3, and 3b, reproduce every count. That was checked
with a separate model before this section was written.

## 4. Patience

Patience works on 1-based line ranges of the whole files and marks lines
changed directly. For a range `old[a, a+n1) × new[b, b+n2)`:

1. If `n1 == 0`, mark the new range changed; if `n2 == 0`, the old range.
2. Collect the lines that occur exactly once in the old range and exactly once
   in the new range. If no line of the new range equals any line of the old
   range at all, mark both ranges changed and stop.
3. Take those unique pairs in old-file order and find the longest sequence
   whose new positions increase (patience sorting: for each pair, place it on
   the first pile whose top has a larger new position, using binary search,
   or on a new pile; a pair whose new position is larger than every top goes
   on a new pile without searching). The sequence is read back from the top
   of the last pile through each pair's link to the top of the previous pile
   at the time it was placed.
4. If there is no such pair, run the Myers path (sections 2 and 3, preparation
   included) on just this range, as if the range were two whole files, and
   copy its flags back.
5. Otherwise walk the sequence. Before each anchor pair, extend it backward
   over equal lines (while both sides are still after the current position),
   and advance the current position forward over equal lines. Recurse on the
   gap between the current position and the extended anchor if either side of
   the gap is non-empty. Then skip the anchor and any following anchors that
   continue it diagonally, and continue after it. After the last anchor,
   treat the range end as the next anchor (no backward extension).

## 5. From flags to an edit script

Walk both files from the end to the start together. Whenever the line before
the current position is changed in either file, collect the run of changed
lines ending there in the old file and the run ending there in the new file
(either may be empty). That pair is one change: delete the old run, insert the
new run. The unchanged lines between changes are kept. Print deletions before
insertions within a change.

## 6. Compaction: where git slides each change

After any of the three algorithms, git runs this pass twice: first over the
old file's flags (with the new file as "the other file"), then over the new
file's flags (with the old file as "the other file"). The indent heuristic is
on by default (`diff.indentHeuristic`, default true since git 2.14).

**Groups.** A group is a maximal run of changed lines in one file. Between two
consecutive unchanged lines there is an empty group. The groups of the two
files correspond one to one, in order, because unchanged lines pair up; walk
them together.

**Sliding.** A group `[s, e)` can slide down by one line when `e` is before
the end of the file and line `s` equals line `e`: line `s` becomes unchanged
and line `e` changed, and the group then absorbs any changed lines right
after it. It can slide up by one when `s > 0` and line `s-1` equals line
`e-1`, absorbing changed lines right before it. Each one-line slide moves the
corresponding group in the other file by one group (down or up) to stay in
step.

For each non-empty group, in order:

1. Repeat until the group's size stops changing:
   - Slide it up as far as it goes. Remember its end as `earliestEnd`. If the
     other file's corresponding group is non-empty here, remember this end
     as `endMatchingOther`; otherwise clear it.
   - Slide it down as far as it goes. After each one-line slide, if the other
     file's corresponding group is non-empty, set `endMatchingOther` to the
     current end.
2. Then choose its final place:
   - If its end is `earliestEnd`, it cannot move; leave it.
   - Else, if `endMatchingOther` is set, slide it up until the other file's
     corresponding group is non-empty, so the change lines up with a change
     in the other file.
   - Else (indent heuristic): let `size` be the group's size and `end` its
     current (lowest) end. Candidate ends run from `max(earliestEnd, end -
     size - 1, end - 100)` up to `end`. Score each candidate end `t` as the
     sum of the split scores (below) at `t` and at `t - size`. Keep the
     candidate whose score compares less than or equal to the best so far, so
     on a tie the later (lower) position wins. Slide the group up until its
     end is the chosen one.
3. With `--diff-algorithm=histogram` only: if the other file's corresponding
   group is non-empty and this group moved in step 1 or 2, run the Myers path
   (sections 2 and 3) on exactly these two groups as two whole files, and copy
   the flags back.

**Indent of a line:** count leading spaces as 1 and tabs as advancing to the
next multiple of 8; other whitespace (carriage return, vertical tab, form
feed) counts 0. Stop at the first non-whitespace byte. A line that is all
whitespace (including its newline) is blank and has no indent (−1). Cap the
indent at 200.

**Measuring a split before line `t`:**
- `endOfFile` is true when `t` is past the last line; then `indent` is −1,
  else `indent` is line `t`'s indent.
- Walk up from line `t-1`: count blank lines as `preBlank`; the first
  non-blank line gives `preIndent`. If 20 blank lines are counted, stop with
  `preIndent = 0`. If the start of the file is reached, `preIndent = -1`.
- Walk down from line `t+1` the same way for `postBlank` and `postIndent`
  (20 blanks gives `postIndent = 0`; reaching the end gives −1).

**Scoring a split** adds to two totals, `indentSum` and `penalty`:
- If `preIndent == -1` and `preBlank == 0`: penalty +1 (start of file).
- If `endOfFile`: penalty +21.
- `postBlankAll` is `1 + postBlank` when `indent == -1`, else 0.
  `totalBlank = preBlank + postBlankAll`.
- penalty += −30 × `totalBlank`, and += 6 × `postBlankAll`.
- `ind` is `indent` if it is not −1, else `postIndent`. `indentSum += ind`.
- Then, with `blanks = totalBlank > 0`:
  - if `ind == -1` or `preIndent == -1`: nothing more;
  - if `ind > preIndent`: penalty += 10 with blanks, −4 without;
  - if `ind == preIndent`: nothing more;
  - otherwise, if `postIndent != -1` and `postIndent > ind`: penalty += 17
    with blanks, 24 without; else penalty += 17 with blanks, 23 without.

**Comparing two scores** A and B: `60 × sign(A.indentSum − B.indentSum) +
(A.penalty − B.penalty)`; negative means A is better.

**Keeping the two files in step.** Number the groups of each file 0, 1, 2,
… in order, counting the empty ones. Groups with the same number correspond.
Keep the current group's number, `k`, as you work. A slide up moves the
unchanged line before the group to its end, so the group becomes group
`k - 1`. Re-read its start and end from the flags, because it may have
absorbed changed lines before it. A slide down makes it group `k + 1`, the
same way. "The other file's corresponding group" is always the other file's
group number `k`, found again from the other file's flags. After placing a
group, go on to group `k + 1`. Don't track the other file with a pointer
that moves on its own; look up its group `k` by number. The other file's flags
don't change while this file is compacted, so list where each of its groups
starts once per pass, in an array indexed by group number, and read group `k`
from that array directly. In this file, find a
group's start and end by stepping from where the group already is, never by
counting groups from the top of the file: either one makes the pass take time
proportional to the file's length for every group, which is quadratic.

**Worked example: `repeated-lines` with patience.** Old is `x y x y x y x`
and new is `x y x y x y x y x`, one letter per line, and the last line of each
has no newline. Patience marks new lines 0 and 1 as inserted. Compaction does
nothing to the old file, which has no changed lines. In the new file:
1. The group is new `[0, 2)`, group number 0. It can't slide up because it
   starts the file, so `earliestEnd` is 2. Old group 0 is empty.
2. Slide down: line 0 equals line 2, giving `[1, 3)` as group 1. Line 1
   equals line 3, giving `[2, 4)`, and so on, through `[6, 8)` as group 6.
   It stops there because line 6 (`x` with a newline) differs from line 8
   (`x` without one). Old groups 1 to 6 are all empty, so `endMatchingOther`
   stays unset.
3. The indent heuristic tries ends `max(2, 8 - 2 - 1, 8 - 100) = 5` through
   8. Every line has indent 0 and there are no blank lines, so every score
   is `indentSum 0, penalty 0`. With "less than or equal" the last
   candidate wins, so the end is 8 and the group stays at `[6, 8)`.
4. Changed new lines are 6 and 7: git's hunk `@@ -4,4 +4,6 @@` with
   `+x` and `+y` after `y x y`.

Myers reaches the same place by another route: it already marks new lines 6
and 7.

`Tests/Fixtures/compaction-vectors.json` holds 400 pairs, made of blank lines,
braces, and indented lines, with git's final changed lines for each
algorithm. A separate model of sections 2, 3, and 6 reproduces every Myers
entry there, and compaction moves something in 62 of them.

## 7. Histogram

`Sources/Diff/Histogram.swift` follows JGit's histogram diff, which is under
the Eclipse Distribution License (BSD-3-Clause). That license is compatible
with MIT; its notice is in `THIRD_PARTY_NOTICES.md`. Its fallback to Myers
uses sections 2 and 3 on the sub-range, and it is followed by section 6
including step 3.
