import Foundation

/// The file-header style for a unified diff.
enum UnifiedStyle {
    case git
    case gnu
}

/// Renders a unified diff (git or GNU style) from the edit script.
///
/// - Parameters:
///   - old: the old text, split into lines with terminators.
///   - new: the new text, split into lines with terminators.
///   - script: the edit script transforming old into new.
///   - context: number of context lines.
///   - style: whether to emit git-style or GNU-style file headers.
///   - oldName, newName: the file names to use in the headers.
func renderUnified(
    old: [String],
    new: [String],
    script: EditScript<String>,
    context: Int,
    style: UnifiedStyle,
    oldName: String,
    newName: String
) -> String {
    // No changes: empty output.
    if script.operations.allSatisfy({
        switch $0 { case .keep: return true; default: return false }
    }) {
        return ""
    }
    let hunks = computeHunks(script: script, old: old, new: new, context: context)
    var out = ""
    out += fileHeader(style: style, oldName: oldName, newName: newName,
                      old: old, new: new)
    for h in hunks {
        out += hunkHeader(h, style: style, old: old)
        var emittedOldMarker = false
        var emittedNewMarker = false
        for (idx, line) in h.body.enumerated() {
            // Body lines carry their own terminators (LF or CRLF). The final
            // line of a file without a trailing newline carries none; git
            // still terminates it before the "\ No newline at end of file"
            // marker so the marker sits on its own line.
            var emitted = line
            let isOldNoNewline = h.oldNoNewline && idx == h.lastOldIdx
            let isNewNoNewline = h.newNoNewline && idx == h.lastNewIdx
            if (isOldNoNewline || isNewNoNewline) && !emitted.hasSuffix("\n") {
                emitted += "\n"
            }
            out += emitted
            // Emit the old marker right after the last old-side line.
            if !emittedOldMarker && isOldNoNewline {
                out += "\\ No newline at end of file\n"
                emittedOldMarker = true
            }
            // Emit the new marker right after the last new-side line. If both
            // markers land on the same line, only one is printed.
            if !emittedNewMarker && isNewNoNewline {
                if emittedOldMarker && isOldNoNewline {
                    // The old marker was just emitted on this same line; the
                    // new marker coincides with it, so skip it.
                    emittedNewMarker = true
                } else {
                    out += "\\ No newline at end of file\n"
                    emittedNewMarker = true
                }
            }
        }
    }
    return out
}

/// The file header lines (everything before the first hunk header).
func fileHeader(
    style: UnifiedStyle,
    oldName: String,
    newName: String,
    old: [String],
    new: [String]
) -> String {
    switch style {
    case .git:
        let oldBlob = SHA1.gitBlobID(Array((old.joined()).utf8))
        let newBlob = SHA1.gitBlobID(Array((new.joined()).utf8))
        return "diff --git a/\(oldName) b/\(newName)\n"
             + "index \(oldBlob)..\(newBlob) 100644\n"
             + "--- a/\(oldName)\n"
             + "+++ b/\(newName)\n"
    case .gnu:
        let date = "2026-01-01 00:00:00"
        return "--- \(oldName)\t\(date)\n"
             + "+++ \(newName)\t\(date)\n"
    }
}

func hunkHeader(_ h: Hunk, style: UnifiedStyle, old: [String]) -> String {
    let oldPart: String
    let newPart: String
    if h.oldCount == 0 {
        oldPart = "-\(h.oldStart),0"
    } else if h.oldCount == 1 {
        oldPart = "-\(h.oldStart)"
    } else {
        oldPart = "-\(h.oldStart),\(h.oldCount)"
    }
    if h.newCount == 0 {
        newPart = "+\(h.newStart),0"
    } else if h.newCount == 1 {
        newPart = "+\(h.newStart)"
    } else {
        newPart = "+\(h.newStart),\(h.newCount)"
    }
    var header = "@@ \(oldPart) \(newPart) @@"
    if style == .git {
        if let fn = functionContext(h: h, old: old) {
            header += " \(fn)"
        }
    }
    return header + "\n"
}

/// Finds the function context for a hunk header (git style).
///
/// Scans backwards from the hunk's first old line, skipping blank and
/// indented lines. The first line starting with a letter or underscore is
/// the function context. Returns nil if no such line is found.
func functionContext(h: Hunk, old: [String]) -> String? {
    // 0-based index of the line to start scanning from.
    // For a pure insertion (oldCount == 0), h.oldStart is the 1-based line
    // number of the last old line before the insertion, so the line before
    // the insertion point is at 0-based index h.oldStart - 1.
    // For a mixed or pure-deletion hunk, h.oldStart is the 1-based first old
    // line, so the line before it is at 0-based index h.oldStart - 2.
    let anchor: Int
    if h.oldCount == 0 {
        anchor = h.oldStart - 1
    } else {
        anchor = h.oldStart - 2
    }
    guard anchor >= 0 else { return nil }
    var i = anchor
    while i >= 0 {
        let line = old[i]
        // Strip the line terminator (LF or CRLF) for the check.
        let stripped = stripTerminator(line)
        if stripped.isEmpty {
            i -= 1
            continue
        }
        // Skip indented lines.
        if let first = stripped.first, first == " " || first == "\t" {
            i -= 1
            continue
        }
        // The line must start with a letter or underscore.
        if let first = stripped.first,
           first.isLetter || first == "_" {
            return stripped
        }
        // Non-letter, non-underscore, non-indented, non-blank: skip and continue.
        i -= 1
    }
    return nil
}
