# Changelog

## 0.1.0

Initial release.

- Myers, patience and histogram diff over lines, words, characters, or any `Hashable` sequence.
- Unified and context diff output matching git and GNU diff byte for byte, including `\ No newline at end of file` markers and CRLF files.
- Word diff (plain and porcelain) matching `git diff --word-diff` byte for byte.
- Patch parser (unified and context formats, git extended headers) and applier with exact match, offsets, and fuzz.
- Patch reversal.
- No dependencies. macOS, iOS, and Linux.