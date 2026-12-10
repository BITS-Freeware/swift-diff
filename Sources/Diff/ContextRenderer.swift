import Foundation

/// Renders a GNU context diff from the edit script.
///
/// - Parameters:
///   - old: the old text, split into lines with terminators.
///   - new: the new text, split into lines with terminators.
///   - script: the edit script transforming old into new.
///   - context: number of context lines.
///   - oldName, newName: the file names to use in the headers.
func renderContext(
    old: [String],
    new: [String],
    script: EditScript<String>,
    context: Int,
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
    // GNU context file header.
    let date = "Thu Jan  1 00:00:00 2026"
    out += "*** \(oldName)\t\(date)\n"
    out += "--- \(newName)\t\(date)\n"
    out += "***************\n"
    for h in hunks {
        out += renderContextHunk(h, script: script, old: old, new: new)
    }
    return out
}

/// Renders a single GNU context hunk (the `*** a,b ****` / `--- c,d ----`
/// pair and their bodies).
///
/// GNU context diff emits two sections per hunk: the `***` section (old file)
/// and the `---` section (new file). Each section's body is emitted only if
/// that side has at least one changed line (deletion, insertion, or
/// substitution). Markers: ` ` context, `-` deletion (old side), `+`
/// insertion (new side), `!` substitution (both sides, when a delete and
/// insert are adjacent in the edit script).
func renderContextHunk(
    _ h: Hunk,
    script: EditScript<String>,
    old: [String],
    new: [String]
) -> String {
    // Build the old-side and new-side line lists with their markers.
    // Each entry is (marker, line) where marker is " " (context), "!" (changed),
    // "-" (delete), or "+" (insert).
    //
    // GNU context diff computes a local diff within each hunk's range, not the
    // global edit script's alignment. This matters when there are repeated
    // lines: the local diff re-aligns the hunk to minimize the change region,
    // which can turn a pure insertion into a substitution.
    var oldLines: [(marker: String, line: String)] = []
    var newLines: [(marker: String, line: String)] = []

    if h.oldCount > 0 && h.newCount > 0 {
        // Both sides have lines: compute a local Myers diff on the hunk's
        // line ranges.
        let oldLo = h.oldStart - 1
        let oldHi = h.oldStart + h.oldCount - 2
        let newLo = h.newStart - 1
        let newHi = h.newStart + h.newCount - 2

        let oldRange = Array(old[oldLo...oldHi])
        let newRange = Array(new[newLo...newHi])

        var localOps = (try? Myers.editScript(old: oldRange, new: newRange)) ?? []

        // Normalize: within each change run (consecutive non-keep ops),
        // reorder so all deletes come before all inserts. This is needed
        // for the substitution check below.
        var normalized: [EditOperation<String>] = []
        var i2 = 0
        while i2 < localOps.count {
            if case .keep(let c) = localOps[i2] {
                normalized.append(.keep(count: c))
                i2 += 1
            } else {
                // Collect the change run.
                var dels = 0
                var ins = 0
                changeRun: while i2 < localOps.count {
                    switch localOps[i2] {
                    case .delete(let c): dels += c
                    case .insert(let c): ins += c
                    case .keep: break changeRun
                    }
                    i2 += 1
                }
                if dels > 0 { normalized.append(.delete(count: dels)) }
                if ins > 0 { normalized.append(.insert(count: ins)) }
            }
        }
        localOps = normalized

        // GNU diff right-aligns the LCS within a change region: if the
        // script ends with ins(a) keep(b) and the first inserted line
        // equals the first kept line, convert to del(b) ins(a+b).
        // This produces the substitution form GNU uses.
        if localOps.count >= 2 {
            if case .insert(let a) = localOps[localOps.count - 2],
               case .keep(let b) = localOps[localOps.count - 1] {
                // Check if the first inserted line equals the first kept line.
                // The insertion is at new[newCount - b - a ..< newCount - b],
                // the keep is at new[newCount - b ..< newCount].
                let insStart = newRange.count - b - a
                let keepStart = newRange.count - b
                if insStart >= 0, keepStart < newRange.count {
                    // Compare line content without trailing newline.
                    func strip(_ s: String) -> String {
                        var r = s
                        while r.hasSuffix("\n") { r.removeLast() }
                        while r.hasSuffix("\r") { r.removeLast() }
                        return r
                    }
                    if strip(newRange[insStart]) == strip(newRange[keepStart]) {
                        localOps.removeLast()
                        localOps.removeLast()
                        localOps.append(.delete(count: b))
                        localOps.append(.insert(count: a + b))
                    }
                }
            }
        }

        var oi = 0
        var ni = 0
        var i = 0
        while i < localOps.count {
            let op = localOps[i]
            switch op {
            case .keep(let c):
                for _ in 0..<c {
                    oldLines.append((" ", oldRange[oi]))
                    newLines.append((" ", newRange[ni]))
                    oi += 1
                    ni += 1
                }
                i += 1
            case .delete(let c):
                let isSubstitution = (i + 1 < localOps.count &&
                                      { if case .insert = localOps[i+1] { return true }; return false }())
                for _ in 0..<c {
                    let marker = isSubstitution ? "!" : "-"
                    oldLines.append((marker, oldRange[oi]))
                    oi += 1
                }
                i += 1
            case .insert(let c):
                let isSubstitution = (i > 0 &&
                                      { if case .delete = localOps[i-1] { return true }; return false }())
                for _ in 0..<c {
                    let marker = isSubstitution ? "!" : "+"
                    newLines.append((marker, newRange[ni]))
                    ni += 1
                }
                i += 1
            }
        }
    } else if h.oldCount > 0 {
        // Pure deletion: all old lines are deleted.
        let oldLo = h.oldStart - 1
        let oldHi = h.oldStart + h.oldCount - 2
        for i in oldLo...oldHi {
            oldLines.append(("-", old[i]))
        }
    } else if h.newCount > 0 {
        // Pure insertion: all new lines are inserted.
        let newLo = h.newStart - 1
        let newHi = h.newStart + h.newCount - 2
        for i in newLo...newHi {
            newLines.append(("+", new[i]))
        }
    }

    // Build the old-side and new-side sections.
    // The no-newline marker goes after the last line of the side that lacks
    // a trailing newline. GNU context diff prints a section's header always
    // (when the side is non-empty) but its body only when that side has at
    // least one changed (non-context) line; an all-context side gets a header
    // with an empty body.
    let oldHasChange = oldLines.contains { $0.marker != " " }
    let newHasChange = newLines.contains { $0.marker != " " }
    let oldEnd = h.oldStart + h.oldCount - 1
    let newEnd = h.newStart + h.newCount - 1
    var out = ""
    if h.oldCount > 0 {
        out += "*** \(h.oldStart),\(oldEnd) ****\n"
        if oldHasChange {
            for (idx, entry) in oldLines.enumerated() {
                out += "\(entry.marker) \(stripNewline(entry.line))"
                if h.oldNoNewline && idx == oldLines.count - 1 {
                    out += "\n\\ No newline at end of file\n"
                } else {
                    out += "\n"
                }
            }
        }
    }
    if h.newCount > 0 {
        out += "--- \(h.newStart),\(newEnd) ----\n"
        if newHasChange {
            for (idx, entry) in newLines.enumerated() {
                out += "\(entry.marker) \(stripNewline(entry.line))"
                if h.newNoNewline && idx == newLines.count - 1 {
                    out += "\n\\ No newline at end of file\n"
                } else {
                    out += "\n"
                }
            }
        }
    }
    return out
}
