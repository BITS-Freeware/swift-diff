# Performance

Measured on the development machine with `swift build -c release` and
`DiffBench`. Times are wall-clock seconds for one `Diff.editScript` run on
two 100,000-line files.

## 0.1.1 (linear preparation and compaction)

| Change | Algorithm | Time (s) | git (s) |
|--------|-----------|----------|---------|
| 1% | myers | 0.018 | 0.018 |
| 1% | patience | 0.023 | 0.019 |
| 1% | histogram | 0.016 | 0.018 |
| 1% | gnu | 0.044 | — |
| 30% | myers | 0.165 | — |
| 30% | patience | 0.170 | — |
| 30% | histogram | 0.249 | — |
| 30% | gnu | 0.342 | — |

git's times are `git diff --no-index --diff-algorithm=<algo>` on the same
100,000-line files with 1% changes, measured with the same tool.

## 0.1.0 (quadratic preparation and compaction)

Before the M8 fix, line preparation counted each line's occurrences by
scanning the other file once per line, and compaction found each group by
walking the flags from the top of the file. Both are now linear (spec
sections 2 and 6). The old numbers, for reference:

| Change | Algorithm | Time (s) |
|--------|-----------|----------|
| 1% | myers | 13.666 |
| 1% | patience | 13.714 |
| 1% | histogram | 8.725 |
| 1% | gnu | 5.080 |
| 30% | myers | 13.604 |
| 30% | patience | 13.612 |
| 30% | histogram | 8.972 |
| 30% | gnu | 5.430 |