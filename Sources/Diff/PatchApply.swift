import Foundation

/// Errors thrown by the patch applier.
public enum ApplyError: Error, Equatable {
    /// A hunk could not be applied (reported as a reject).
    case rejectedHunk(Int)
}

/// Applies unified and context patches to text.
///
/// Hunks are applied in order. Each hunk is first tried at its stated
/// position; if that fails, the hunk is searched for within the file (offset)
/// and with progressively trimmed context (fuzz), like `patch`. A hunk that
/// cannot be applied is reported as a reject.
public enum PatchApplier {

    /// Applies `patch` to `text` (the old side) and returns the new text.
    ///
    /// The first file in the patch is applied to `text`. A hunk that cannot be
    /// applied throws `ApplyError.rejectedHunk` with its 1-based index.
    public static func apply(_ patch: Patch, to text: String) throws -> String {
        guard let file = patch.files.first else {
            // An empty patch (e.g. `git diff` of two identical files) has
            // nothing to apply and leaves the text unchanged.
            return text
        }
        guard !file.hunks.isEmpty else {
            // A patch with no hunks (e.g. a mode-only change) leaves the text
            // unchanged.
            return text
        }
        var lines = PatchParser.splitLines(text)
        var offset = 0
        for (idx, hunk) in file.hunks.enumerated() {
            let result = applyHunk(hunk: hunk, lines: &lines, offset: offset)
            if !result.applied {
                throw ApplyError.rejectedHunk(idx + 1)
            }
            offset = result.newOffset
        }
        return lines.joined()
    }

    /// Applies the patch text (unified or context) to `text`.
    public static func apply(_ patchText: String, to text: String) throws -> String {
        let patch = try PatchParser.parse(patchText)
        return try apply(patch, to: text)
    }

    /// Reverses a patch: the old and new sides are swapped, so the result can
    /// be applied to the new text to recover the old text.
    public static func reverse(_ patch: Patch) -> Patch {
        var files = patch.files
        for i in 0..<files.count {
            files[i].oldName = patch.files[i].newName
            files[i].newName = patch.files[i].oldName
            files[i].oldMode = patch.files[i].newMode
            files[i].newMode = patch.files[i].oldMode
            files[i].oldHash = patch.files[i].newHash
            files[i].newHash = patch.files[i].oldHash
            files[i].isNew = patch.files[i].isDelete
            files[i].isDelete = patch.files[i].isNew
            var hunks: [PatchHunk] = []
            for h in patch.files[i].hunks {
                var lines: [PatchLine] = []
                for l in h.lines {
                    switch l.kind {
                    case .context:
                        lines.append(l)
                    case .deletion:
                        lines.append(PatchLine(kind: .insertion, content: l.content, terminator: l.terminator))
                    case .insertion:
                        lines.append(PatchLine(kind: .deletion, content: l.content, terminator: l.terminator))
                    }
                }
                hunks.append(PatchHunk(
                    oldStart: h.newStart, oldCount: h.newCount,
                    newStart: h.oldStart, newCount: h.oldCount,
                    lines: lines, lastOldIdx: h.lastNewIdx, lastNewIdx: h.lastOldIdx
                ))
            }
            files[i].hunks = hunks
        }
        return Patch(files: files, isContext: patch.isContext)
    }

    // MARK: - Hunk application

    /// Applies one hunk to `lines`, searching from the expected position with
    /// offset and fuzz. Returns whether it applied, the fuzz used, and the
    /// updated cumulative offset.
    private static func applyHunk(
        hunk: PatchHunk, lines: inout [String], offset: Int
    ) -> (applied: Bool, fuzz: Int, newOffset: Int) {
        // Build the old-side and new-side blocks as full lines (content plus
        // terminator), so they match and splice against `lines` directly.
        var oldBlock: [String] = []
        var newBlock: [String] = []
        for line in hunk.lines {
            let full = line.content + line.terminator
            switch line.kind {
            case .context:
                oldBlock.append(full)
                newBlock.append(full)
            case .deletion:
                oldBlock.append(full)
            case .insertion:
                newBlock.append(full)
            }
        }
        let O = oldBlock.count
        let N = newBlock.count

        // A pure insertion has no old-side lines to match.
        if O == 0 {
            let pos = max(0, min(hunk.oldStart + offset, lines.count))
            lines.insert(contentsOf: newBlock, at: pos)
            return (true, 0, offset + N)
        }

        // Expected 0-based index of the first old-side line.
        let expected = hunk.oldStart - 1 + offset

        // Count leading and trailing context lines (the trimmable edges).
        var lead = 0
        while lead < hunk.lines.count && hunk.lines[lead].kind == .context { lead += 1 }
        var trail = 0
        while trail < hunk.lines.count && hunk.lines[hunk.lines.count - 1 - trail].kind == .context {
            trail += 1
        }

        for fuzz in 0...2 {
            let trimLead = min(fuzz, lead)
            let trimTrail = min(fuzz, trail)
            // The core is the hunk minus the trimmed (fuzzed) context edges.
            let coreOld = Array(oldBlock[trimLead ..< O - trimTrail])
            let coreNew = Array(newBlock[trimLead ..< N - trimTrail])
            guard !coreOld.isEmpty else { continue }
            // `coreOld[0]` is `oldBlock[trimLead]`, expected at `expected + trimLead`.
            if let p = findBlock(coreOld, in: lines, near: expected + trimLead) {
                // Replace only the matched core; the trimmed context edges are
                // left untouched (fuzz).
                lines.replaceSubrange(p ..< p + coreOld.count, with: coreNew)
                return (true, fuzz, offset + (N - O))
            }
        }
        return (false, 0, offset)
    }

    /// Finds `block` in `lines`, searching outward from `near`. Returns the
    /// 0-based index of the match, or nil.
    private static func findBlock(_ block: [String], in lines: [String], near: Int) -> Int? {
        let n = lines.count
        let b = block.count
        guard b > 0, n >= b else { return nil }
        var step = 0
        while true {
            let lo = near - step
            let hi = near + step
            if lo < 0 && hi >= n { break }
            for c in [lo, hi] where c >= 0 && c + b <= n {
                if matches(lines, at: c, block) { return c }
            }
            step += 1
        }
        return nil
    }

    /// True if `block` matches `lines` starting at 0-based index `pos`.
    private static func matches(_ lines: [String], at pos: Int, _ block: [String]) -> Bool {
        let n = lines.count
        let b = block.count
        guard pos >= 0, pos + b <= n else { return false }
        for k in 0..<b where lines[pos + k] != block[k] {
            return false
        }
        return true
    }
}
