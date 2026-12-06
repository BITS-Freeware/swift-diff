import Foundation

/// A single hunk in a unified diff: a contiguous region of the old and new
/// sequences, including context lines, that contains at least one change.
///
/// `oldStart` and `newStart` are 1-based line numbers of the first line of the
/// hunk on each side. When a side contributes zero lines (a pure insertion or
/// deletion at the very start), the start is 0 and the count is 0.
struct Hunk {
    /// 1-based first old line in the hunk, or 0 if the hunk has no old lines.
    let oldStart: Int
    /// Number of old lines (context + deletions) in the hunk.
    let oldCount: Int
    /// 1-based first new line in the hunk, or 0 if the hunk has no new lines.
    let newStart: Int
    /// Number of new lines (context + insertions) in the hunk.
    let newCount: Int
    /// The body lines of the hunk (context, deletions, insertions), each
    /// already prefixed with the unified-diff marker (` `, `-`, `+`).
    let body: [String]
    /// The index in `body` of the last line that belongs to the old side
    /// (a context or deletion line), or -1 if the hunk has no old-side lines.
    let lastOldIdx: Int
    /// The index in `body` of the last line that belongs to the new side
    /// (a context or insertion line), or -1 if the hunk has no new-side lines.
    let lastNewIdx: Int
    /// Whether the old file's final line lacks a trailing newline and is
    /// included in this hunk (so a `\ No newline` marker is needed after the
    /// last old-side line).
    let oldNoNewline: Bool
    /// Whether the new file's final line lacks a trailing newline and is
    /// included in this hunk.
    let newNoNewline: Bool
}

/// Splits an edit script into hunks with `context` lines of surrounding
/// context, merging hunks whose unchanged gap is at most `2 * context` (the
/// same rule git and GNU diff use).
///
/// The edit script must transform `old` into `new` exactly.
func computeHunks(
    script: EditScript<String>,
    old: [String],
    new: [String],
    context: Int
) -> [Hunk] {
    // Walk the edit script, recording the old and new line index (0-based)
    // at the start of each operation.
    struct OpInfo {
        let kind: EditOperation<String>
        let oldStart: Int  // 0-based old line index at op start
        let newStart: Int  // 0-based new line index at op start
    }
    var ops: [OpInfo] = []
    var oi = 0
    var ni = 0
    for op in script.operations {
        switch op {
        case .keep(let c):
            ops.append(OpInfo(kind: op, oldStart: oi, newStart: ni))
            oi += c
            ni += c
        case .insert(let c):
            ops.append(OpInfo(kind: op, oldStart: oi, newStart: ni))
            ni += c
        case .delete(let c):
            ops.append(OpInfo(kind: op, oldStart: oi, newStart: ni))
            oi += c
        }
    }

    // Identify change regions: maximal runs of consecutive change operations
    // (insert or delete). A keep operation separates regions.
    struct Region {
        var firstOp: Int
        var lastOp: Int
    }
    var regions: [Region] = []
    var i = 0
    while i < ops.count {
        if isChange(ops[i].kind) {
            var j = i
            while j < ops.count && isChange(ops[j].kind) {
                j += 1
            }
            regions.append(Region(firstOp: i, lastOp: j - 1))
            i = j
        } else {
            i += 1
        }
    }

    // Expand each region by `context` lines on each side, then merge regions
    // whose expanded ranges are close enough (gap <= 2*context on both sides).
    struct Expanded {
        var oldLo: Int  // 0-based inclusive
        var oldHi: Int  // 0-based inclusive
        var newLo: Int
        var newHi: Int
        var firstOp: Int
        var lastOp: Int
    }
    var expanded: [Expanded] = []
    for r in regions {
        let oldLo0 = ops[r.firstOp].oldStart
        let newLo0 = ops[r.firstOp].newStart
        var oldHi0 = oldLo0
        var newHi0 = newLo0
        var hasDelete = false
        var hasInsert = false
        for k in r.firstOp...r.lastOp {
            switch ops[k].kind {
            case .delete(let c):
                oldHi0 = max(oldHi0, ops[k].oldStart + c - 1)
                hasDelete = true
            case .insert(let c):
                newHi0 = max(newHi0, ops[k].newStart + c - 1)
                hasInsert = true
            default:
                break
            }
        }
        // For a pure insertion, the old side is a point (p) and the context
        // range is [p-context, p+context-1]. For a pure deletion, the new
        // side is a point and the range is [p-context, p+context-1].
        // For a mixed region, both sides are real ranges.
        var oldLo = oldLo0 - context
        var oldHi = oldHi0 + context
        var newLo = newLo0 - context
        var newHi = newHi0 + context
        if !hasDelete {
            // Pure insertion: old range is [p-context, p+context-1].
            oldHi = oldLo0 + context - 1
        }
        if !hasInsert {
            // Pure deletion: new range is [p-context, p+context-1].
            newHi = newLo0 + context - 1
        }
        oldLo = max(0, oldLo)
        oldHi = min(old.count - 1, oldHi)
        newLo = max(0, newLo)
        newHi = min(new.count - 1, newHi)
        // Clamp: if oldHi < oldLo, the old range is empty.
        if oldHi < oldLo { oldHi = oldLo - 1 }
        if newHi < newLo { newHi = newLo - 1 }
        expanded.append(Expanded(oldLo: oldLo, oldHi: oldHi, newLo: newLo, newHi: newHi,
                                 firstOp: r.firstOp, lastOp: r.lastOp))
    }

    // Merge overlapping or adjacent expanded regions. Two regions are merged
    // when the unchanged gap between them is at most 2*context on both sides.
    var merged: [Expanded] = []
    for e in expanded {
        if let last = merged.indices.last {
            var m = merged[last]
            let oldGapOK = e.oldLo <= m.oldHi + 2 * context + 1
            let newGapOK = e.newLo <= m.newHi + 2 * context + 1
            if oldGapOK && newGapOK {
                m.oldHi = max(m.oldHi, e.oldHi)
                m.newHi = max(m.newHi, e.newHi)
                m.firstOp = min(m.firstOp, e.firstOp)
                m.lastOp = max(m.lastOp, e.lastOp)
                merged[last] = m
                continue
            }
        }
        merged.append(e)
    }

    // Build hunks from the merged regions.
    //
    // For every hunk — pure insertion, pure deletion, or mixed — the old side
    // is the line range [oldLo, oldHi] and the new side is [newLo, newHi].
    // A pure insertion still has context lines on the old side (the lines
    // before and after the insertion point); a pure deletion still has
    // context lines on the new side. The only time a side is genuinely empty
    // is when its range collapses to zero length (e.g. an insertion at the
    // very start with no context), which the range arithmetic handles
    // naturally.
    var hunks: [Hunk] = []
    for m in merged {
        let oldLines = m.oldHi >= m.oldLo ? Array(old[m.oldLo...m.oldHi]) : []
        let newLines = m.newHi >= m.newLo ? Array(new[m.newLo...m.newHi]) : []
        let oldStart1 = oldLines.isEmpty ? m.oldLo : m.oldLo + 1
        let newStart1 = newLines.isEmpty ? m.newLo : m.newLo + 1
        let oldCount = oldLines.count
        let newCount = newLines.count

        let (body, lastOldIdx, lastNewIdx) = buildBody(
            old: old, new: new, script: script,
            oldLo: m.oldLo, oldHi: m.oldHi,
            newLo: m.newLo, newHi: m.newHi
        )
        let oldNoNewline: Bool
        let newNoNewline: Bool
        oldNoNewline = old.count > 0
            && m.oldHi == old.count - 1
            && !hasLineTerminator(old[old.count - 1])
        newNoNewline = new.count > 0
            && m.newHi == new.count - 1
            && !hasLineTerminator(new[new.count - 1])
        hunks.append(Hunk(
            oldStart: oldStart1, oldCount: oldCount,
            newStart: newStart1, newCount: newCount,
            body: body,
            lastOldIdx: lastOldIdx, lastNewIdx: lastNewIdx,
            oldNoNewline: oldNoNewline, newNoNewline: newNoNewline
        ))
    }
    return hunks
}

private func isChange(_ op: EditOperation<String>) -> Bool {
    switch op {
    case .insert, .delete: return true
    case .keep: return false
    }
}

/// Strips the line terminator (LF or CRLF) from a line.
///
/// `\r\n` is a single grapheme cluster in Swift, so `dropLast(2)` would drop
/// two grapheme clusters (the CRLF and the preceding character). Use
/// `dropLast()` (one grapheme cluster) for CRLF.
func stripTerminator(_ line: String) -> String {
    if line.hasSuffix("\r\n") {
        return String(line.dropLast())
    }
    if line.hasSuffix("\n") {
        return String(line.dropLast())
    }
    return line
}

/// Strips only the trailing `\n` from a line, keeping a `\r` if present.
///
/// GNU context diff keeps the carriage return of a CRLF line in its output
/// (it prints the line content plus the `\r`, then the newline), so the
/// context renderer strips only the `\n`.
///
/// The check must look at the last Unicode scalar, not `hasSuffix("\n")`:
/// `\r\n` is a single grapheme cluster in Swift, so `hasSuffix("\n")` is
/// false for a CRLF line and the `\n` would not be stripped. Dropping the
/// last scalar removes the `\n` while leaving a preceding `\r` in place.
func stripNewline(_ line: String) -> String {
    if line.unicodeScalars.last == UnicodeScalar(10) {
        return String(line.unicodeScalars.dropLast())
    }
    return line
}

/// Whether a line ends with a line terminator (LF or CRLF).
func hasLineTerminator(_ line: String) -> Bool {
    line.hasSuffix("\n") || line.hasSuffix("\r\n")
}

/// Builds the body lines of a hunk by walking the edit script over the hunk's
/// old and new line ranges. Each line is prefixed with the unified-diff
/// marker: ` ` for context, `-` for deletion, `+` for insertion.
///
/// The line content keeps its original terminator (LF or CRLF) so the output
/// matches git and GNU diff byte for byte. The final line of a file that lacks
/// a trailing newline keeps no terminator; the renderer adds the
/// `\ No newline at end of file` marker after it.
///
/// `old` and `new` are the full line arrays. `oldLo`/`oldHi` and `newLo`/`newHi`
/// are the 0-based inclusive bounds of the hunk's context range on each side.
///
/// Returns the body, the index of the last old-side line, and the index of
/// the last new-side line.
private func buildBody(
    old: [String],
    new: [String],
    script: EditScript<String>,
    oldLo: Int,
    oldHi: Int,
    newLo: Int,
    newHi: Int
) -> ([String], Int, Int) {
    var body: [String] = []
    var lastOldIdx = -1
    var lastNewIdx = -1
    var oi = 0  // absolute 0-based old line index
    var ni = 0  // absolute 0-based new line index
    for op in script.operations {
        switch op {
        case .keep(let c):
            for _ in 0..<c {
                if oi >= oldLo && oi <= oldHi && ni >= newLo && ni <= newHi {
                    body.append(" " + old[oi])
                    lastOldIdx = body.count - 1
                    lastNewIdx = body.count - 1
                }
                oi += 1
                ni += 1
            }
        case .delete(let c):
            for _ in 0..<c {
                if oi >= oldLo && oi <= oldHi {
                    body.append("-" + old[oi])
                    lastOldIdx = body.count - 1
                }
                oi += 1
            }
        case .insert(let c):
            for _ in 0..<c {
                if ni >= newLo && ni <= newHi {
                    body.append("+" + new[ni])
                    lastNewIdx = body.count - 1
                }
                ni += 1
            }
        }
    }
    return (body, lastOldIdx, lastNewIdx)
}
