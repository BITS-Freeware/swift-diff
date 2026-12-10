import Foundation

/// A single line in a patch hunk body.
///
/// `content` is the line text without its terminator; `terminator` is the
/// line terminator as it appears in the patch (`"\n"`, `"\r\n"`, or `""` when
/// the line is the last line of a file and has no trailing newline).
public struct PatchLine: Equatable {
    public enum Kind: Equatable {
        case context
        case deletion
        case insertion
    }
    public let kind: Kind
    public let content: String
    public var terminator: String

    public init(kind: Kind, content: String, terminator: String) {
        self.kind = kind
        self.content = content
        self.terminator = terminator
    }
}

/// A single hunk in a patch.
///
/// `oldStart`/`newStart` are the 1-based first line numbers on each side, or
/// 0 when that side contributes no lines (a pure insertion or deletion at the
/// very start). `oldCount`/`newCount` are the number of lines on each side.
public struct PatchHunk: Equatable {
    public let oldStart: Int
    public let oldCount: Int
    public let newStart: Int
    public let newCount: Int
    /// The body lines, in patch order (context, deletion, insertion).
    public let lines: [PatchLine]
    /// The index in `lines` of the last old-side line (context or deletion),
    /// or -1 if the hunk has no old-side lines.
    public let lastOldIdx: Int
    /// The index in `lines` of the last new-side line (context or insertion),
    /// or -1 if the hunk has no new-side lines.
    public let lastNewIdx: Int
}

/// One file's worth of a patch: its header (names, modes, hashes, extended
/// headers) and its hunks.
public struct PatchFile: Equatable {
    public var oldName: String
    public var newName: String
    public var oldMode: String?
    public var newMode: String?
    public var oldHash: String?
    public var newHash: String?
    /// Whether the patch marks this file as new (`new file mode`).
    public var isNew: Bool
    /// Whether the patch marks this file as deleted (`deleted file mode`).
    public var isDelete: Bool
    /// Whether the patch marks this file as renamed (`rename from`/`rename to`).
    public var isRename: Bool
    /// The source and destination names of a rename, when present.
    public var renameFrom: String?
    public var renameTo: String?
    public var hunks: [PatchHunk]
}

/// A parsed patch: one or more files, in the order they appear.
public struct Patch: Equatable {
    public var files: [PatchFile]
    /// True when the patch is in context format (rather than unified).
    public var isContext: Bool

    public init(files: [PatchFile], isContext: Bool = false) {
        self.files = files
        self.isContext = isContext
    }
}

/// Errors thrown by the patch parser.
public enum PatchError: Error, Equatable {
    case malformed(String)
}

/// Parses unified and context patches.
public enum PatchParser {
    /// Parses a unified or context patch into a `Patch`.
    ///
    /// Git extended headers (`index`, `new file mode`, `deleted file mode`,
    /// `rename from`/`rename to`, `similarity index`) are read and kept but not
    /// acted on.
    public static func parse(_ text: String) throws -> Patch {
        // Patch files are line-oriented and conventionally end with a newline.
        // A patch whose final line lacks one (e.g. a Swift string literal)
        // would otherwise lose that line's terminator, so normalize it.
        //
        // Check the last *scalar*, not `hasSuffix("\n")`: a CRLF terminator is
        // a single Character, so `hasSuffix("\n")` is false for a CRLF file
        // even though its final scalar is LF. Testing the scalar catches both
        // LF- and CRLF-terminated text and avoids appending a spurious line.
        let endsWithNewline = text.unicodeScalars.last?.value == 0x0a
        let normalized = text.isEmpty || endsWithNewline ? text : text + "\n"
        let lines = splitLines(normalized)
        // An empty patch (e.g. `git diff` of two identical files, which
        // produces no output) is a valid no-op, not a malformed patch.
        if lines.isEmpty {
            return Patch(files: [], isContext: false)
        }
        var files: [PatchFile] = []
        var i = 0
        let n = lines.count
        while i < n {
            let line = lines[i]
            if line.hasPrefix("diff --git ") || line.hasPrefix("*** ") || line.hasPrefix("--- ") {
                let (file, consumed, isContext) = try parseFile(lines: lines, from: i)
                i += consumed
                files.append(file)
                if isContext {
                    return Patch(files: files, isContext: true)
                }
                continue
            }
            i += 1
        }
        guard !files.isEmpty else {
            throw PatchError.malformed("no file headers found")
        }
        return Patch(files: files, isContext: false)
    }

    /// Splits text into lines keeping the line terminator attached to each
    /// line (so CRLF stays attached and a missing final newline is preserved).
    static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var scalars: [Unicode.Scalar] = []
        for scalar in text.unicodeScalars {
            scalars.append(scalar)
            if scalar.value == 0x0A {
                lines.append(String(String.UnicodeScalarView(scalars)))
                scalars.removeAll(keepingCapacity: true)
            }
        }
        if !scalars.isEmpty {
            lines.append(String(String.UnicodeScalarView(scalars)))
        }
        return lines
    }

    /// Parses one file starting at `lines[from]` (a `diff --git` or `***`
    /// line). Returns the file, the number of lines consumed, and whether the
    /// file is in context format.
    private static func parseFile(
        lines: [String], from: Int
    ) throws -> (PatchFile, Int, Bool) {
        let n = lines.count
        var i = from
        var oldName = ""
        var newName = ""
        var oldMode: String? = nil
        var newMode: String? = nil
        var oldHash: String? = nil
        var newHash: String? = nil
        var isNew = false
        var isDelete = false
        var isRename = false
        var renameFrom: String? = nil
        var renameTo: String? = nil
        var hunks: [PatchHunk] = []
        var isContext = false

        // Git header: `diff --git a/X b/Y`.
        if lines[i].hasPrefix("diff --git ") {
            let rest = String(lines[i].dropFirst("diff --git ".count))
            // `a/X b/Y`; take the last path component of each for the name.
            let parts = rest.split(separator: " ").map(String.init)
            if parts.count >= 2 {
                oldName = parts[0].dropPrefix("a/")
                newName = parts[1].dropPrefix("b/")
            }
            i += 1
            // Git extended headers between `diff --git` and `---`.
            while i < n {
                let l = lines[i].dropTerminator()
                if l.hasPrefix("--- ") || l.hasPrefix("*** ") { break }
                if l.hasPrefix("index ") {
                    let h = l.dropPrefix("index ")
                    // `1111111..2222222 100644` — split on the first `..`.
                    if let dot = h.range(of: "..") {
                        oldHash = String(h[..<dot.lowerBound])
                        newHash = String(h[dot.upperBound...]).split(separator: " ").first.map(String.init)
                    }
                } else if l.hasPrefix("new file mode ") {
                    newMode = l.dropPrefix("new file mode ")
                    isNew = true
                } else if l.hasPrefix("deleted file mode ") {
                    oldMode = l.dropPrefix("deleted file mode ")
                    isDelete = true
                } else if l.hasPrefix("rename from ") {
                    renameFrom = l.dropPrefix("rename from ")
                    isRename = true
                } else if l.hasPrefix("rename to ") {
                    renameTo = l.dropPrefix("rename to ")
                    isRename = true
                } else if l.hasPrefix("old mode ") {
                    oldMode = l.dropPrefix("old mode ")
                } else if l.hasPrefix("new mode ") {
                    newMode = l.dropPrefix("new mode ")
                }
                // `similarity index`, `Binary files ... differ`, etc. are
                // read and ignored.
                i += 1
            }
        }

        // File header: `--- old` / `+++ new` (git) or `*** old` / `--- new`
        // (context).
        if i < n && (lines[i].hasPrefix("--- ") || lines[i].hasPrefix("*** ")) {
            let oldMarker = lines[i].hasPrefix("*** ") ? "*** " : "--- "
            oldName = parseFileName(String(lines[i].dropFirst(oldMarker.count)))
            i += 1
            if i < n && (lines[i].hasPrefix("+++ ") || lines[i].hasPrefix("--- ")) {
                let newMarker = lines[i].hasPrefix("+++ ") ? "+++ " : "--- "
                newName = parseFileName(String(lines[i].dropFirst(newMarker.count)))
                i += 1
            }
        }

        // Hunks.
        while i < n {
            let l = lines[i]
            if l.hasPrefix("@@ ") {
                let (hunk, consumed) = try parseUnifiedHunk(lines: lines, from: i)
                hunks.append(hunk)
                i += consumed
            } else if l.hasPrefix("*** ") && l.contains(" ****") {
                // Context hunk: `*** start,count ****` followed by `--- start,count ----`.
                let (hunk, consumed) = try parseContextHunk(lines: lines, from: i)
                hunks.append(hunk)
                i += consumed
                isContext = true
            } else if l.hasPrefix("diff --git ") || l.hasPrefix("*** ") && !l.contains(" ****") {
                break
            } else {
                i += 1
            }
        }

        return (PatchFile(
            oldName: oldName, newName: newName,
            oldMode: oldMode, newMode: newMode,
            oldHash: oldHash, newHash: newHash,
            isNew: isNew, isDelete: isDelete, isRename: isRename,
            renameFrom: renameFrom, renameTo: renameTo,
            hunks: hunks
        ), i - from, isContext)
    }

    /// Parses a unified hunk starting at `lines[from]` (`@@ ... @@`).
    private static func parseUnifiedHunk(
        lines: [String], from: Int
    ) throws -> (PatchHunk, Int) {
        let n = lines.count
        let header = lines[from]
        // `@@ -oldStart[,oldCount] +newStart[,newCount] @@ [heading]`
        let atEnd = header.range(of: "@@", options: .backwards)?.lowerBound
        guard let atEnd else {
            throw PatchError.malformed("bad hunk header: \(header)")
        }
        let inner = String(header[header.index(header.startIndex, offsetBy: 3)..<atEnd])
        // inner is like `-1,3 +1,4` (leading space dropped by dropFirst).
        let fields = inner.split(separator: " ").map(String.init)
        guard fields.count == 2 else {
            throw PatchError.malformed("bad hunk header: \(header)")
        }
        let (oldStart, oldCount) = try parseRange(fields[0])
        let (newStart, newCount) = try parseRange(fields[1])

        var i = from + 1
        var body: [PatchLine] = []
        var lastOldIdx = -1
        var lastNewIdx = -1
        var oldSeen = 0
        var newSeen = 0
        while i < n {
            let l = lines[i]
            if l.hasPrefix("@@ ") { break }
            if l.hasPrefix("diff --git ") { break }
            let first = l.unicodeScalars.first
            switch first?.value {
            case 0x20: // ' ' context
                let (content, term) = stripMarker(l, marker: " ")
                body.append(PatchLine(kind: .context, content: content, terminator: term))
                lastOldIdx = body.count - 1
                lastNewIdx = body.count - 1
                oldSeen += 1
                newSeen += 1
            case 0x2D: // '-' deletion
                let (content, term) = stripMarker(l, marker: "-")
                body.append(PatchLine(kind: .deletion, content: content, terminator: term))
                lastOldIdx = body.count - 1
                oldSeen += 1
            case 0x2B: // '+' insertion
                let (content, term) = stripMarker(l, marker: "+")
                body.append(PatchLine(kind: .insertion, content: content, terminator: term))
                lastNewIdx = body.count - 1
                newSeen += 1
            case 0x5C: // '\' no-newline marker
                // The preceding line (if any) has no trailing newline.
                if let last = body.indices.last {
                    body[last].terminator = ""
                }
            default:
                // A line with no marker inside a hunk body is malformed.
                throw PatchError.malformed("unexpected line in hunk: \(l)")
            }
            i += 1
        }
        // Sanity: the counts must match the body.
        guard oldSeen == oldCount, newSeen == newCount else {
            throw PatchError.malformed(
                "hunk counts mismatch: header says \(oldCount)/\(newCount), body has \(oldSeen)/\(newSeen)"
            )
        }
        let hunk = PatchHunk(
            oldStart: oldStart, oldCount: oldCount,
            newStart: newStart, newCount: newCount,
            lines: body, lastOldIdx: lastOldIdx, lastNewIdx: lastNewIdx
        )
        return (hunk, i - from)
    }

    /// Parses a context hunk starting at `lines[from]` (`*** start,count ****`).
    private static func parseContextHunk(
        lines: [String], from: Int
    ) throws -> (PatchHunk, Int) {
        let n = lines.count
        // `*** start,count ****`
        let oldHeader = lines[from]
        let (oldStart, oldCount) = try parseContextRange(oldHeader, marker: "*** ")
        var i = from + 1

        // The old block: lines until the `--- start,count ----` header.
        var oldLines: [PatchLine] = []
        while i < n {
            let raw = lines[i]
            let l = raw.dropTerminator()
            if l.hasPrefix("--- ") && l.hasSuffix("----") { break }
            if l.hasPrefix("*** ") && l.contains(" ****") { break }
            // `\ No newline at end of file`: the preceding line has no
            // trailing newline. It is a marker, not a content line.
            if l.hasPrefix("\\") {
                if let last = oldLines.indices.last {
                    oldLines[last].terminator = ""
                }
                i += 1
                continue
            }
            let (content, term) = stripContextMarker(raw)
            let kind: PatchLine.Kind
            switch l.unicodeScalars.first?.value {
            case 0x21: kind = .deletion   // '!' changed (old side)
            case 0x2D: kind = .deletion   // '-' deletion
            default:   kind = .context
            }
            oldLines.append(PatchLine(kind: kind, content: content, terminator: term))
            i += 1
        }
        guard i < n else {
            throw PatchError.malformed("missing new-side context header")
        }
        let newHeader = lines[i].dropTerminator()
        guard newHeader.hasPrefix("--- ") && newHeader.hasSuffix("----") else {
            throw PatchError.malformed("missing new-side context header")
        }
        let (newStart, newCount) = try parseContextRange(newHeader, marker: "--- ")
        i += 1

        // The new block: lines until the next hunk or EOF.
        var newLines: [PatchLine] = []
        while i < n {
            let raw = lines[i]
            let l = raw.dropTerminator()
            if l.hasPrefix("*** ") && l.contains(" ****") { break }
            if l.hasPrefix("--- ") && l.hasSuffix("----") { break }
            if l.hasPrefix("@@ ") { break }
            if l.hasPrefix("diff --git ") { break }
            // `\ No newline at end of file`: the preceding line has no
            // trailing newline. It is a marker, not a content line.
            if l.hasPrefix("\\") {
                if let last = newLines.indices.last {
                    newLines[last].terminator = ""
                }
                i += 1
                continue
            }
            let (content, term) = stripContextMarker(raw)
            let kind: PatchLine.Kind
            switch l.unicodeScalars.first?.value {
            case 0x21: kind = .insertion   // '!' changed (new side)
            case 0x2B: kind = .insertion   // '+' insertion
            default:   kind = .context
            }
            newLines.append(PatchLine(kind: kind, content: content, terminator: term))
            i += 1
        }

        // Rebuild a unified-style body from the old and new blocks.
        //
        // Context lines appear in both blocks, in the same order, and act as
        // anchors. Changes (deletions/insertions) sit between consecutive
        // context anchors. We walk the two blocks in lockstep, using the
        // context lines as the shared spine:
        //
        //   - A context line in the old block pairs with the next context line
        //     in the new block. The deletions before it (old side) and the
        //     insertions before it (new side) are emitted, then the context
        //     line, then both advance past it.
        //   - When one block runs out of context lines, the remaining changes
        //     in the other block are emitted as pure insertions/deletions.
        var body: [PatchLine] = []
        var lastOldIdx = -1
        var lastNewIdx = -1
        var oi = 0
        var ni = 0
        let oMax = oldLines.count
        let nMax = newLines.count

        // Find the index of the next context line in a block from `from`.
        func nextContext(_ lines: [PatchLine], _ from: Int) -> Int {
            var j = from
            while j < lines.count && lines[j].kind != .context { j += 1 }
            return j
        }

        while oi < oMax || ni < nMax {
            let oCtx = nextContext(oldLines, oi)
            let nCtx = nextContext(newLines, ni)
            let oHasCtx = oCtx < oMax
            let nHasCtx = nCtx < nMax

            if oHasCtx && nHasCtx {
                // Both have a next context anchor. Emit the changes before it
                // on each side, then the shared context line.
                // Deletions in the old block before oCtx.
                while oi < oCtx {
                    body.append(PatchLine(kind: .deletion, content: oldLines[oi].content, terminator: oldLines[oi].terminator))
                    lastOldIdx = body.count - 1
                    oi += 1
                }
                // Insertions in the new block before nCtx.
                while ni < nCtx {
                    body.append(PatchLine(kind: .insertion, content: newLines[ni].content, terminator: newLines[ni].terminator))
                    lastNewIdx = body.count - 1
                    ni += 1
                }
                // The shared context line.
                body.append(PatchLine(kind: .context, content: oldLines[oCtx].content, terminator: oldLines[oCtx].terminator))
                lastOldIdx = body.count - 1
                lastNewIdx = body.count - 1
                oi = oCtx + 1
                ni = nCtx + 1
            } else if oHasCtx && !nHasCtx {
                // Old block still has context; new block is exhausted.
                // Emit remaining old-side changes as deletions, then the
                // context line (which is unchanged, so it also goes to new).
                while oi < oCtx {
                    body.append(PatchLine(kind: .deletion, content: oldLines[oi].content, terminator: oldLines[oi].terminator))
                    lastOldIdx = body.count - 1
                    oi += 1
                }
                body.append(PatchLine(kind: .context, content: oldLines[oCtx].content, terminator: oldLines[oCtx].terminator))
                lastOldIdx = body.count - 1
                lastNewIdx = body.count - 1
                oi = oCtx + 1
                // New block exhausted: nothing more to emit from it.
                ni = nMax
            } else if !oHasCtx && nHasCtx {
                // New block still has context; old block is exhausted.
                while ni < nCtx {
                    body.append(PatchLine(kind: .insertion, content: newLines[ni].content, terminator: newLines[ni].terminator))
                    lastNewIdx = body.count - 1
                    ni += 1
                }
                body.append(PatchLine(kind: .context, content: newLines[nCtx].content, terminator: newLines[nCtx].terminator))
                lastOldIdx = body.count - 1
                lastNewIdx = body.count - 1
                ni = nCtx + 1
                oi = oMax
            } else {
                // Neither has a context anchor left: emit remaining changes.
                while oi < oMax {
                    body.append(PatchLine(kind: .deletion, content: oldLines[oi].content, terminator: oldLines[oi].terminator))
                    lastOldIdx = body.count - 1
                    oi += 1
                }
                while ni < nMax {
                    body.append(PatchLine(kind: .insertion, content: newLines[ni].content, terminator: newLines[ni].terminator))
                    lastNewIdx = body.count - 1
                    ni += 1
                }
            }
        }
        let hunk = PatchHunk(
            oldStart: oldStart, oldCount: oldCount,
            newStart: newStart, newCount: newCount,
            lines: body, lastOldIdx: lastOldIdx, lastNewIdx: lastNewIdx
        )
        return (hunk, i - from)
    }

    /// Parses a unified range like `-1,3` or `+1` into (start, count).
    /// The leading `-`/`+` is the side marker, not a sign. The count defaults
    /// to 1 when omitted.
    private static func parseRange(_ s: String) throws -> (Int, Int) {
        // Drop the side marker (`-` or `+`).
        let body = s.first == "-" || s.first == "+" ? String(s.dropFirst()) : s
        let parts = body.split(separator: ",").map(String.init)
        guard let start = Int(parts[0]) else {
            throw PatchError.malformed("bad range: \(s)")
        }
        let count = parts.count >= 2 ? (Int(parts[1]) ?? 1) : 1
        return (start, count)
    }

    /// Parses a context range like `*** 1,13 ****` into (start, count).
    private static func parseContextRange(_ line: String, marker: String) throws -> (Int, Int) {
        let rest = String(line.dropFirst(marker.count))
        // rest is like `1,13 ****` or `1 ****`.
        let fields = rest.split(separator: " ").map(String.init)
        guard let first = fields.first else {
            throw PatchError.malformed("bad context range: \(line)")
        }
        let parts = first.split(separator: ",").map(String.init)
        guard let start = Int(parts[0]) else {
            throw PatchError.malformed("bad context range: \(line)")
        }
        let count = parts.count >= 2 ? (Int(parts[1]) ?? 1) : 1
        return (start, count)
    }

    /// Strips a one-character marker from the front of a body line and splits
    /// off the terminator. Returns (content, terminator).
    ///
    /// The terminator is split on a *scalar* basis: Swift treats `\r\n` as a
    /// single grapheme cluster, so a Character-based `dropLast(2)` would drop
    /// the CRLF cluster plus one real character.
    private static func stripMarker(_ line: String, marker: String) -> (String, String) {
        var rest = line
        if !rest.isEmpty {
            rest = String(rest.dropFirst())
        }
        // Split off the terminator on a scalar basis.
        if rest.hasSuffix("\r\n") {
            return (rest.dropLastScalars(2), "\r\n")
        }
        if rest.hasSuffix("\n") {
            return (rest.dropLastScalars(1), "\n")
        }
        return (rest, "")
    }

    /// Strips the one-character tag and the following space from a context
    /// body line, and splits off the terminator. Returns (content, terminator).
    ///
    /// The terminator is split on a *scalar* basis: `\r\n` is a single
    /// grapheme cluster in Swift, so a Character-based `dropLast(2)` would drop
    /// the CRLF cluster plus the preceding content character.
    private static func stripContextMarker(_ line: String) -> (String, String) {
        var rest = line
        // Drop the tag char and the following separator space.
        if rest.count >= 2 {
            rest = String(rest.dropFirst(2))
        } else if !rest.isEmpty {
            rest = String(rest.dropFirst())
        }
        if rest.hasSuffix("\r\n") {
            return (rest.dropLastScalars(2), "\r\n")
        }
        if rest.hasSuffix("\n") {
            return (rest.dropLastScalars(1), "\n")
        }
        return (rest, "")
    }

    /// Parses a file name from a `---`/`+++`/`***` header, dropping the
    /// `a/`/`b/` prefix and any trailing tab-separated timestamp.
    private static func parseFileName(_ s: String) -> String {
        var name = s.dropTerminator()
        if let tab = name.firstIndex(of: "\t") {
            name = String(name[..<tab])
        }
        // Drop a leading `a/` or `b/` (git) but not a real path component.
        if name.hasPrefix("a/") || name.hasPrefix("b/") {
            name = String(name.dropFirst(2))
        }
        return name
    }
}

private extension String {
    /// Drops a prefix if present; returns self otherwise.
    func dropPrefix(_ prefix: String) -> String {
        if hasPrefix(prefix) {
            return String(dropFirst(prefix.count))
        }
        return self
    }

    /// Drops a trailing line terminator (`\r\n` or `\n`), if present.
    ///
    /// Operates on a scalar basis: Swift treats `\r\n` as a single grapheme
    /// cluster, so a Character-based `dropLast(2)` would drop the CRLF cluster
    /// plus one real character.
    func dropTerminator() -> String {
        if hasSuffix("\r\n") {
            return dropLastScalars(2)
        }
        if hasSuffix("\n") {
            return dropLastScalars(1)
        }
        return self
    }

    /// Drops the last `n` Unicode scalars (not Characters).
    func dropLastScalars(_ n: Int) -> String {
        let scalars = unicodeScalars
        guard n > 0, scalars.count >= n else { return self }
        let end = scalars.index(scalars.endIndex, offsetBy: -n)
        return String(scalars[..<end])
    }
}
