# Performance

Measured on the development machine with `swift build -c release` and
`DiffBench`. Times are wall-clock seconds for one `Diff.editScript` run.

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