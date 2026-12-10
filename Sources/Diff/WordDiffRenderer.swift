import Foundation

/// Renders a word diff (plain or porcelain) from the line-level edit script.
///
/// Within each changed region git pairs the deleted lines with the inserted
/// lines positionally (after `normalize`, deletions come first, then
/// insertions) and runs a word-level diff over each pair. Unpaired lines
/// stand alone.
///
/// Plain form (git's `--word-diff`): a pair with unchanged words prints
/// inline — unchanged text bare, removed text in `[-` `-]`, added text in
/// `{+` `+}` — followed by the line's terminator. A pair with no unchanged
/// words prints as a block: `[-old-]` and `{+new+}` on one line. Unpaired
/// lines print as blocks.
///
/// Porcelain form (git's `--word-diff=porcelain`): each pair prints its
/// fragments grouped into lines — consecutive unchanged fragments
/// concatenate into one line with a space marker, each removed or added
/// fragment gets its own line with a `-` or `+` marker — and a bare `~`
/// line closes the pair. A whitespace-only pair prints the new line as
/// context. Unpaired lines print whole with their marker and a `~`.
/// Context lines print as ` ` + line + `~`.
func renderWordDiff(
    old: String,
    new: String,
    unit: WordDiffUnit,
    algorithm: DiffAlgorithm,
    porcelain: Bool,
    oldName: String,
    newName: String
) -> String {
    let oldLines = LineTokenizer().tokenize(old)
    let newLines = LineTokenizer().tokenize(new)
    let script = normalize(
        (try? Diff.editScript(old: oldLines, new: newLines, algorithm: algorithm))
            ?? EditScript<String>.empty
    )
    // No changes: empty output, like git.
    if script.operations.allSatisfy({
        if case .keep = $0 { return true } else { return false }
    }) {
        return ""
    }
    let context = 3
    let hunks = computeHunks(script: script, old: oldLines, new: newLines,
                             context: context)
    var out = ""
    out += fileHeader(style: .git, oldName: oldName, newName: newName,
                      old: oldLines, new: newLines)
    for h in hunks {
        out += hunkHeader(h, style: .git, old: oldLines)
        out += renderHunk(h: h, old: oldLines, new: newLines, script: script,
                          unit: unit, porcelain: porcelain)
    }
    return out
}

/// The hunk's 0-based inclusive old and new line ranges, from the header
/// counts. A side with zero lines (a pure insert or delete at a file edge)
/// gets an empty range.
private func hunkRanges(_ h: Hunk) -> (Int, Int, Int, Int) {
    let oldLo = h.oldCount == 0 ? 0 : h.oldStart - 1
    let oldHi = h.oldCount == 0 ? -1 : h.oldStart + h.oldCount - 2
    let newLo = h.newCount == 0 ? 0 : h.newStart - 1
    let newHi = h.newCount == 0 ? -1 : h.newStart + h.newCount - 2
    return (oldLo, oldHi, newLo, newHi)
}

/// Renders one hunk's body: context lines as they are, change regions
/// paired and word-diffed.
private func renderHunk(
    h: Hunk,
    old: [String],
    new: [String],
    script: EditScript<String>,
    unit: WordDiffUnit,
    porcelain: Bool
) -> String {
    let (oldLo, oldHi, newLo, newHi) = hunkRanges(h)
    var out = ""
    var oi = 0
    var ni = 0
    var i = 0
    let ops = script.operations
    while i < ops.count {
        switch ops[i] {
        case .keep(let c):
            for _ in 0..<c {
                if oi >= oldLo && oi <= oldHi && ni >= newLo && ni <= newHi {
                    let line = old[oi]
                    if porcelain {
                        out += " " + line
                        if line.unicodeScalars.last != UnicodeScalar(10) { out += "\n" }
                        out += "~\n"
                    } else {
                        out += line
                        if line.unicodeScalars.last != UnicodeScalar(10) { out += "\n" }
                    }
                }
                oi += 1
                ni += 1
            }
            i += 1
        case .delete, .insert:
            // Gather the maximal run of consecutive change ops.
            var regionOld: [String] = []
            var regionNew: [String] = []
            var j = i
            regionLoop: while j < ops.count {
                switch ops[j] {
                case .delete(let c):
                    for _ in 0..<c {
                        if oi >= oldLo && oi <= oldHi {
                            regionOld.append(old[oi])
                        }
                        oi += 1
                    }
                    j += 1
                case .insert(let c):
                    for _ in 0..<c {
                        if ni >= newLo && ni <= newHi {
                            regionNew.append(new[ni])
                        }
                        ni += 1
                    }
                    j += 1
                case .keep(let c) where c == 0:
                    j += 1
                case .keep:
                    // A real keep ends the run: stop here, do not consume
                    // it. The outer loop processes it next.
                    break regionLoop
                }
            }
            if porcelain {
                out += renderRegionPorcelain(regionOld: regionOld,
                                             regionNew: regionNew, unit: unit)
            } else {
                out += renderRegionPlain(regionOld: regionOld,
                                         regionNew: regionNew, unit: unit)
            }
            i = j
        }
    }
    return out
}

/// One fragment of a word-level diff: unchanged, removed, or added text.
private enum Fragment {
    case keep(String)
    case delete(String)
    case insert(String)
}

/// Word-level diff of one old line's text against one new line's text
/// (both without terminators), returning merged fragments in order. When
/// the two sides have the same words (only whitespace runs differ) the
/// result is empty and the caller prints the new line unmarked.
///
/// Two rules from git's output shape the fragments:
///
/// - When the diff has no unchanged token at all, the whole line is one
///   change: one delete fragment and one insert fragment, whitespace
///   included (git prints `[-X Y-]{+P Q+}`, not two changes around the
///   kept space).
/// - A whitespace-only run between two changes belongs to the changes,
///   never to an unchanged fragment: `a b c d` -> `a b x y` prints
///   `a b [-c d-]{+x y+}`, with the space between the changes absorbed.
private func lineFragments(
    oldText: String,
    newText: String,
    unit: WordDiffUnit
) -> [Fragment] {
    let oldTokens = tokens(oldText, unit)
    let newTokens = tokens(newText, unit)
    let oldNorm = normalizedTokens(oldTokens)
    let newNorm = normalizedTokens(newTokens)
    if oldNorm == newNorm {
        return []
    }
    let script = normalize(
        (try? Diff.editScript(old: oldNorm, new: newNorm)) ?? EditScript<String>.empty
    )
    // No unchanged word at all: the whole line is one change. The check
    // runs over the non-space tokens: whitespace tokens are always kept by
    // the normalized diff, so a keep of a space does not mean the line has
    // an unchanged word. `gamma delta` vs `completely different` shares no
    // word, so git prints the whole line as one change.
    let nonSpaceOld = oldTokens.filter { !$0.unicodeScalars.allSatisfy({ isWordSpace($0) }) }
    let nonSpaceNew = newTokens.filter { !$0.unicodeScalars.allSatisfy({ isWordSpace($0) }) }
    let wordScript = normalize(
        (try? Diff.editScript(old: nonSpaceOld, new: nonSpaceNew)) ?? EditScript<String>.empty
    )
    let hasKeep = wordScript.operations.contains {
        if case .keep(let c) = $0, c > 0 { return true } else { return false }
    }
    if !hasKeep {
        var result: [Fragment] = []
        if !oldTokens.isEmpty {
            result.append(.delete(oldText))
        }
        if !newTokens.isEmpty {
            result.append(.insert(newText))
        }
        return result
    }
    // Map each normalized token back to the span of raw tokens it covers:
    // a whitespace run collapses to one " " token whose span is the whole
    // run; each non-space token maps to itself. Walking the normalized
    // script then prints the raw text with correct whitespace.
    func spans(_ toks: [String]) -> [(Int, Int)] {
        var result: [(Int, Int)] = []
        var i = 0
        while i < toks.count {
            if toks[i].unicodeScalars.allSatisfy({ isWordSpace($0) }) {
                var j = i
                while j < toks.count
                    && toks[j].unicodeScalars.allSatisfy({ isWordSpace($0) }) {
                    j += 1
                }
                result.append((i, j))
                i = j
            } else {
                result.append((i, i + 1))
                i += 1
            }
        }
        return result
    }
    let oldSpans = spans(oldTokens)
    let newSpans = spans(newTokens)
    var fragments: [Fragment] = []
    var oi = 0
    var ni = 0
    // Append a fragment, merging it with the previous one when it has the
    // same kind: git prints one marker pair per contiguous run.
    func append(_ f: Fragment) {
        if let last = fragments.indices.last {
            switch (fragments[last], f) {
            case (.keep(let a), .keep(let b)):
                fragments[last] = .keep(a + b); return
            case (.delete(let a), .delete(let b)):
                fragments[last] = .delete(a + b); return
            case (.insert(let a), .insert(let b)):
                fragments[last] = .insert(a + b); return
            default:
                break
            }
        }
        fragments.append(f)
    }
    for op in script.operations {
        switch op {
        case .keep(let c):
            for _ in 0..<c {
                let (lo, hi) = oldSpans[oi]
                append(.keep(joinTokens(oldTokens, lo, hi)))
                oi += 1
                ni += 1
            }
        case .delete(let c):
            for _ in 0..<c {
                let (lo, hi) = oldSpans[oi]
                append(.delete(joinTokens(oldTokens, lo, hi)))
                oi += 1
            }
        case .insert(let c):
            for _ in 0..<c {
                let (lo, hi) = newSpans[ni]
                append(.insert(joinTokens(newTokens, lo, hi)))
                ni += 1
            }
        }
    }
    // Absorb whitespace-only keep fragments that sit between two changes:
    // git treats the whitespace between two changes as part of the change,
    // so `hello, world!` vs `goodbye, mars!` prints one change covering
    // both, with the space between them absorbed, not two changes around a
    // kept space. A keep that is not whitespace-only, or that is not
    // between two changes, stays.
    //
    // The absorbed whitespace joins the change on both sides: the old side
    // gets the space where it was in the old text, the new side gets the
    // space where it is in the new text. When the previous fragment is a
    // delete and the next is an insert, the space joins both, so the run
    // merge prints `[-hello, world-]{+goodbye, mars+}` with the space in
    // both blocks.
    var absorbed: [Fragment] = []
    var i = 0
    while i < fragments.count {
        if case .keep(let s) = fragments[i],
           s.unicodeScalars.allSatisfy({ isWordSpace($0) }),
           !absorbed.isEmpty,
           i + 1 < fragments.count {
            // Whitespace between two fragments: merge it into the previous
            // fragment, and into the next one when the previous is a change
            // (delete or insert) and the next continues the change.
            let prev = absorbed.removeLast()
            switch prev {
            case .keep(let t):
                absorbed.append(.keep(t + s))
            case .delete(let t):
                absorbed.append(.delete(t + s))
                // Also add the space to the next fragment when it is an
                // insert: the change run needs the space on both sides.
                if case .insert(let u) = fragments[i + 1] {
                    absorbed.append(.insert(s + u))
                    i += 2
                    continue
                }
            case .insert(let t):
                absorbed.append(.insert(t + s))
                // Also add the space to the next fragment when it is a
                // delete: the change run needs the space on both sides.
                if case .delete(let u) = fragments[i + 1] {
                    absorbed.append(.delete(s + u))
                    i += 2
                    continue
                }
            }
            i += 1
            continue
        }
        absorbed.append(fragments[i])
        i += 1
    }
    // Move leading whitespace from an insert fragment to a preceding keep:
    // git assigns the space before an inserted word to the unchanged text,
    // so `x y` -> `x y z` prints `x y {+z+}`, not `x y[--]{+ z+}`. The
    // space is unchanged content that happens to sit before the insertion.
    var shifted: [Fragment] = []
    for f in absorbed {
        if case .insert(let s) = f,
           let last = shifted.indices.last,
           case .keep(let k) = shifted[last] {
            // Count the leading whitespace scalars.
            var leadCount = 0
            for sc in s.unicodeScalars {
                if isWordSpace(sc) {
                    leadCount += 1
                } else {
                    break
                }
            }
            if leadCount > 0 && leadCount < s.unicodeScalars.count {
                let scalars = Array(s.unicodeScalars)
                let lead = String(String.UnicodeScalarView(scalars[0..<leadCount]))
                let rest = String(String.UnicodeScalarView(scalars[leadCount...]))
                shifted[last] = .keep(k + lead)
                shifted.append(.insert(rest))
                continue
            }
        }
        shifted.append(f)
    }
    // Move trailing whitespace from an insert fragment to a following keep:
    // git assigns the space after an inserted word to the unchanged text,
    // so `d Y e` prints `{+Y+} e`, not `{+Y +}e`. The space is unchanged
    // content that happens to sit after the insertion. This runs after the
    // leading-whitespace shift so both directions are handled.
    var trailing: [Fragment] = []
    var j = 0
    while j < shifted.count {
        if case .insert(let s) = shifted[j],
           j + 1 < shifted.count,
           case .keep(let k) = shifted[j + 1] {
            // Count the trailing whitespace scalars.
            var trailCount = 0
            for sc in s.unicodeScalars.reversed() {
                if isWordSpace(sc) {
                    trailCount += 1
                } else {
                    break
                }
            }
            if trailCount > 0 && trailCount < s.unicodeScalars.count {
                let scalars = Array(s.unicodeScalars)
                let rest = String(String.UnicodeScalarView(scalars[0..<(scalars.count - trailCount)]))
                let trail = String(String.UnicodeScalarView(scalars[(scalars.count - trailCount)...]))
                trailing.append(.insert(rest))
                trailing.append(.keep(trail + k))
                j += 2
                continue
            }
        }
        trailing.append(shifted[j])
        j += 1
    }
    // Merge adjacent same-kind fragments the shifts may have created.
    var merged: [Fragment] = []
    for f in trailing {
        if let last = merged.indices.last {
            switch (merged[last], f) {
            case (.keep(let a), .keep(let b)):
                merged[last] = .keep(a + b); continue
            case (.delete(let a), .delete(let b)):
                merged[last] = .delete(a + b); continue
            case (.insert(let a), .insert(let b)):
                merged[last] = .insert(a + b); continue
            default:
                break
            }
        }
        merged.append(f)
    }
    return merged
}

/// The tokens of one line's text at the given granularity.
private func tokens(_ text: String, _ unit: WordDiffUnit) -> [String] {
    switch unit {
    case .words:
        return WordTokenizer().tokenize(text)
    case .characters:
        return WordTokenizer.characters(text)
    }
}

/// Joins the tokens in [lo, hi) into one string.
private func joinTokens(_ toks: [String], _ lo: Int, _ hi: Int) -> String {
    var out = ""
    for i in lo..<hi { out += toks[i] }
    return out
}

/// Collapses whitespace runs to a single space token, keeping non-space
/// tokens. Used only for the comparison, never for printing.
private func normalizedTokens(_ toks: [String]) -> [String] {
    var result: [String] = []
    var inSpace = false
    for t in toks {
        if t.unicodeScalars.allSatisfy({ isWordSpace($0) }) {
            if !inSpace {
                result.append(" ")
                inSpace = true
            }
        } else {
            result.append(t)
            inSpace = false
        }
    }
    return result
}

/// Renders a changed region in plain form: positional line pairs, word
/// -diffed, then unpaired lines as blocks.
///
/// When the region's two texts have the same words (only whitespace runs
/// differ — including a newline replacing a space), git prints the region
/// with no markers at all.
private func renderRegionPlain(
    regionOld: [String],
    regionNew: [String],
    unit: WordDiffUnit
) -> String {
    let oldText = regionOld.joined()
    let newText = regionNew.joined()
    if normalizedTokens(tokens(oldText, unit))
        == normalizedTokens(tokens(newText, unit)) {
        return newText
    }
    var out = ""
    // Pairing rule: a region with one line on each side pairs them
    // positionally and word-diffs the pair. A region with more than one
    // line on each side pairs lines positionally when the pair shares at
    // least one word (git pairs changed lines by word similarity); the
    // lines that do not pair fall back to git's rule of pairing the last
    // deleted line with the first inserted line, leaving the rest as
    // standalone blocks.
    let nOld = regionOld.count
    let nNew = regionNew.count
    if nOld == 1 && nNew == 1 {
        out += renderPairPlain(oldLine: regionOld[0], newLine: regionNew[0],
                               unit: unit)
        return out
    }
    if nOld > 0 && nNew == 0 {
        for line in regionOld {
            out += "[-" + stripTerminator(line) + "-]"
                + (lineTerminator(line) ?? "\n")
        }
        return out
    }
    if nNew > 0 && nOld == 0 {
        // Pure insertion: git prints the leading whitespace run of the
        // FIRST inserted line bare (unmarked) and the rest of that line
        // inside `{+...+}`. Later lines print whole. A whitespace-only
        // first line prints bare with no marker.
        var first = true
        for line in regionNew {
            let text = stripTerminator(line)
            let term = lineTerminator(line) ?? "\n"
            if text.isEmpty {
                // An empty inserted line prints as a bare newline.
                out += term
                continue
            }
            if first {
                first = false
                var leadCount = 0
                for sc in text.unicodeScalars {
                    if isWordSpace(sc) {
                        leadCount += 1
                    } else {
                        break
                    }
                }
                if leadCount == text.unicodeScalars.count {
                    // Whitespace-only line: print bare.
                    out += text + term
                    continue
                }
                if leadCount > 0 {
                    let scalars = Array(text.unicodeScalars)
                    let lead = String(String.UnicodeScalarView(scalars[0..<leadCount]))
                    let rest = String(String.UnicodeScalarView(scalars[leadCount...]))
                    out += lead + "{+" + rest + "+}" + term
                    continue
                }
            }
            out += "{+" + text + "+}" + term
        }
        return out
    }
    if nOld > 0 && nNew > 0 {
        // Pair positionally when the pair shares a word.
        var pairedOld = [Bool](repeating: false, count: nOld)
        var pairedNew = [Bool](repeating: false, count: nNew)
        var pairs: [(Int, Int)] = []
        for k in 0..<min(nOld, nNew) {
            if sharesWord(stripTerminator(regionOld[k]),
                          stripTerminator(regionNew[k])) {
                pairedOld[k] = true
                pairedNew[k] = true
                pairs.append((k, k))
            }
        }
        // An old line whose positional partner shares no word looks for
        // any unpaired new line that does share one: git pairs changed
        // lines by word similarity, not only by position.
        for k in 0..<nOld where !pairedOld[k] {
            for m in 0..<nNew where !pairedNew[m] {
                if sharesWord(stripTerminator(regionOld[k]),
                              stripTerminator(regionNew[m])) {
                    pairedOld[k] = true
                    pairedNew[m] = true
                    pairs.append((k, m))
                    break
                }
            }
        }
        // The unpaired remainder pairs the last deletion with the first
        // insertion, when both sides have unpaired lines.
        if let lastUnpairedOld = pairedOld.lastIndex(where: { !$0 }),
           let firstUnpairedNew = pairedNew.firstIndex(where: { !$0 }) {
            pairedOld[lastUnpairedOld] = true
            pairedNew[firstUnpairedNew] = true
            pairs.append((lastUnpairedOld, firstUnpairedNew))
        }
        // Emit in the new file's line order: walk the new lines, printing
        // each unpaired line as an insertion and each paired line as its
        // pair's word diff. Unpaired old lines print before all of them
        // (git prints the deletions that have no partner first).
        var pairOfNew = [Int?](repeating: nil, count: nNew)
        for (idx, pair) in pairs.enumerated() {
            pairOfNew[pair.1] = idx
        }
        var splitFirstInserted = false
        for k in 0..<nOld where !pairedOld[k] {
            out += "[-" + stripTerminator(regionOld[k]) + "-]"
                + (lineTerminator(regionOld[k]) ?? "\n")
        }
        for k in 0..<nNew {
            if let idx = pairOfNew[k] {
                out += renderPairPlain(oldLine: regionOld[pairs[idx].0],
                                       newLine: regionNew[k], unit: unit)
            } else {
                // An unpaired inserted line: the first one splits its
                // leading whitespace bare, like the first line of a pure
                // insertion. Later ones print whole.
                let text = stripTerminator(regionNew[k])
                let term = lineTerminator(regionNew[k]) ?? "\n"
                if !splitFirstInserted {
                    splitFirstInserted = true
                    var leadCount = 0
                    for sc in text.unicodeScalars {
                        if isWordSpace(sc) {
                            leadCount += 1
                        } else {
                            break
                        }
                    }
                    if leadCount == text.unicodeScalars.count {
                        out += text + term
                        continue
                    }
                    if leadCount > 0 {
                        let scalars = Array(text.unicodeScalars)
                        let lead = String(String.UnicodeScalarView(scalars[0..<leadCount]))
                        let rest = String(String.UnicodeScalarView(scalars[leadCount...]))
                        out += lead + "{+" + rest + "+}" + term
                        continue
                    }
                }
                out += "{+" + text + "+}" + term
            }
        }
        return out
    }
    return out
}

/// Whether two lines share at least one word (non-whitespace token).
private func sharesWord(_ a: String, _ b: String) -> Bool {
    func words(_ s: String) -> Set<String> {
        Set(WordTokenizer().tokenize(s))
            .filter { !$0.unicodeScalars.allSatisfy({ isWordSpace($0) }) }
    }
    return !words(a).isDisjoint(with: words(b))
}

/// Renders one paired line in plain form: the word-level diff of the two
/// lines, inline when they share a word, as a block when they do not.
private func renderPairPlain(
    oldLine: String,
    newLine: String,
    unit: WordDiffUnit
) -> String {
    let term = lineTerminator(newLine) ?? lineTerminator(oldLine) ?? "\n"
    let fragments = lineFragments(oldText: stripTerminator(oldLine),
                                  newText: stripTerminator(newLine),
                                  unit: unit)
    if fragments.isEmpty {
        // Only whitespace differs: print the new line unmarked.
        return newLine
    }
    let hasKeep = fragments.contains {
        if case .keep = $0 { return true } else { return false }
    }
    var out = ""
    if hasKeep {
        var i = 0
        while i < fragments.count {
            switch fragments[i] {
            case .keep(let s):
                out += s
                i += 1
            case .delete, .insert:
                var del = ""
                var ins = ""
                var sawDelete = false
                var sawInsert = false
                changeRun: while i < fragments.count {
                    switch fragments[i] {
                    case .delete(let s):
                        del += s
                        sawDelete = true
                        i += 1
                    case .insert(let s):
                        ins += s
                        sawInsert = true
                        i += 1
                    case .keep:
                        break changeRun
                    }
                }
                // Print only the sides that have content: git prints
                // `[-old-]` and `{+new+}` only when that side changed.
                if sawDelete {
                    out += "[-" + del + "-]"
                }
                if sawInsert {
                    out += "{+" + ins + "+}"
                }
            }
        }
    } else {
        // No unchanged words: one block line. Skip a side that is empty.
        let oldStripped = stripTerminator(oldLine)
        let newStripped = stripTerminator(newLine)
        if !oldStripped.isEmpty {
            out += "[-" + oldStripped + "-]"
        }
        if !newStripped.isEmpty {
            out += "{+" + newStripped + "+}"
        }
    }
    out += term
    return out
}

/// Renders a changed region in porcelain form: each pair's fragments
/// grouped into lines, then a `~`. Whitespace-only pairs print the new
/// line as context. Unpaired lines print whole.
///
/// Grouping: an unchanged fragment extends the current line (which starts
/// as a context line); a removed or added fragment ends the current line
/// and starts its own. Each line ends with a newline; the pair ends with
/// a `~` line.
private func renderRegionPorcelain(
    regionOld: [String],
    regionNew: [String],
    unit: WordDiffUnit
) -> String {
    let oldText = regionOld.joined()
    let newText = regionNew.joined()
    if normalizedTokens(tokens(oldText, unit))
        == normalizedTokens(tokens(newText, unit)) {
        // The region's words are unchanged (only whitespace runs differ,
        // including a newline replacing a space): git prints the new side's
        // lines as context, each followed by a `~`. The old side's lines
        // print as context too when there are more of them.
        var out = ""
        let count = max(regionOld.count, regionNew.count)
        for k in 0..<count {
            let line = k < regionNew.count ? regionNew[k] : regionOld[k]
            out += " " + line
            if line.unicodeScalars.last != UnicodeScalar(10) { out += "\n" }
            out += "~\n"
        }
        return out
    }
    var out = ""
    // Pairing rule (same as the plain form): a region with one line on
    // each side pairs them positionally. A region with more than one line
    // on each side pairs the LAST deleted line with the FIRST inserted
    // line and leaves every other line unpaired.
    let nOld = regionOld.count
    let nNew = regionNew.count
    if nOld == 1 && nNew == 1 {
        out += renderPairPorcelain(oldLine: regionOld[0],
                                   newLine: regionNew[0], unit: unit)
        return out
    }
    if nOld > 0 && nNew == 0 {
        for line in regionOld {
            out += "-" + stripTerminator(line) + "\n~\n"
        }
        return out
    }
    if nNew > 0 && nOld == 0 {
        // Pure insertion: the first inserted line's leading whitespace
        // prints as a context line, the rest of that line as an inserted
        // line. Later lines print whole.
        var first = true
        for line in regionNew {
            let text = stripTerminator(line)
            if text.isEmpty {
                // An empty inserted line prints as just a `~` separator,
                // with no `+` content line.
                out += "~\n"
                continue
            }
            if first {
                first = false
                var leadCount = 0
                for sc in text.unicodeScalars {
                    if isWordSpace(sc) {
                        leadCount += 1
                    } else {
                        break
                    }
                }
                if leadCount == text.unicodeScalars.count {
                    // Whitespace-only line: print as context, no ~ (it is
                    // part of the inserted line's split, not a real
                    // context line).
                    out += " " + text + "\n"
                    continue
                }
                if leadCount > 0 {
                    let scalars = Array(text.unicodeScalars)
                    let lead = String(String.UnicodeScalarView(scalars[0..<leadCount]))
                    let rest = String(String.UnicodeScalarView(scalars[leadCount...]))
                    out += " " + lead + "\n"
                    out += "+" + rest + "\n~\n"
                    continue
                }
            }
            out += "+" + text + "\n~\n"
        }
        return out
    }
    if nOld > 0 && nNew > 0 {
        // Same pairing rule as the plain form: pair positionally when the
        // pair shares a word; an old line whose positional partner shares
        // no word looks for any unpaired new line that does; the unpaired
        // remainder pairs the last deletion with the first insertion.
        var pairedOld = [Bool](repeating: false, count: nOld)
        var pairedNew = [Bool](repeating: false, count: nNew)
        var pairs: [(Int, Int)] = []
        for k in 0..<min(nOld, nNew) {
            if sharesWord(stripTerminator(regionOld[k]),
                          stripTerminator(regionNew[k])) {
                pairedOld[k] = true
                pairedNew[k] = true
                pairs.append((k, k))
            }
        }
        for k in 0..<nOld where !pairedOld[k] {
            for m in 0..<nNew where !pairedNew[m] {
                if sharesWord(stripTerminator(regionOld[k]),
                              stripTerminator(regionNew[m])) {
                    pairedOld[k] = true
                    pairedNew[m] = true
                    pairs.append((k, m))
                    break
                }
            }
        }
        if let lastUnpairedOld = pairedOld.lastIndex(where: { !$0 }),
           let firstUnpairedNew = pairedNew.firstIndex(where: { !$0 }) {
            pairedOld[lastUnpairedOld] = true
            pairedNew[firstUnpairedNew] = true
            pairs.append((lastUnpairedOld, firstUnpairedNew))
        }
        // Emit in the new file's line order, like the plain form.
        var pairOfNew = [Int?](repeating: nil, count: nNew)
        for (idx, pair) in pairs.enumerated() {
            pairOfNew[pair.1] = idx
        }
        var splitFirstInserted = false
        for k in 0..<nOld where !pairedOld[k] {
            out += "-" + stripTerminator(regionOld[k]) + "\n~\n"
        }
        for k in 0..<nNew {
            if let idx = pairOfNew[k] {
                out += renderPairPorcelain(oldLine: regionOld[pairs[idx].0],
                                           newLine: regionNew[k], unit: unit)
            } else {
                // An unpaired inserted line: the first one splits its
                // leading whitespace into a context line, like the first
                // line of a pure insertion.
                let text = stripTerminator(regionNew[k])
                if !splitFirstInserted {
                    splitFirstInserted = true
                    var leadCount = 0
                    for sc in text.unicodeScalars {
                        if isWordSpace(sc) {
                            leadCount += 1
                        } else {
                            break
                        }
                    }
                    if leadCount == text.unicodeScalars.count {
                        out += " " + text + "\n"
                        continue
                    }
                    if leadCount > 0 {
                        let scalars = Array(text.unicodeScalars)
                        let lead = String(String.UnicodeScalarView(scalars[0..<leadCount]))
                        let rest = String(String.UnicodeScalarView(scalars[leadCount...]))
                        out += " " + lead + "\n"
                        out += "+" + rest + "\n~\n"
                        continue
                    }
                }
                out += "+" + text + "\n~\n"
            }
        }
        return out
    }
    return out
}

/// Renders one paired line in porcelain form: the word-level diff of the
/// two lines, each fragment on its own marked line, then a `~`.
private func renderPairPorcelain(
    oldLine: String,
    newLine: String,
    unit: WordDiffUnit
) -> String {
    var out = ""
    let fragments = lineFragments(oldText: stripTerminator(oldLine),
                                  newText: stripTerminator(newLine),
                                  unit: unit)
    if fragments.isEmpty {
        // Only whitespace differs: the new line is unchanged content.
        out += " " + newLine
        if newLine.unicodeScalars.last != UnicodeScalar(10) { out += "\n" }
        out += "~\n"
        return out
    }
    // The fragment list already has whitespace between changes absorbed
    // (lineFragments does that), so the grouping below only needs to
    // merge a run of consecutive changes into one line per side: git
    // prints `-hello, world!` and `+goodbye, mars!`, not one line per
    // fragment.
    var line = ""          // current line's text (no marker)
    var lineMarker: Character = " "
    var lineOpen = false   // whether a line is being built
    func flushLine() {
        if lineOpen {
            out += String(lineMarker)
            out += line
            if line.unicodeScalars.last != UnicodeScalar(10) { out += "\n" }
            line = ""
            lineOpen = false
        }
    }
    var i = 0
    while i < fragments.count {
        switch fragments[i] {
        case .keep(let s):
            // Unchanged text extends the current line, opening a
            // context line when none is open.
            if !lineOpen {
                lineMarker = " "
                lineOpen = true
            }
            line += s
            i += 1
        case .delete, .insert:
            // A change run: close any open line, then print the whole
            // run as one removed line and one added line.
            flushLine()
            var del = ""
            var ins = ""
            changeRun: while i < fragments.count {
                switch fragments[i] {
                case .delete(let s):
                    del += s
                    i += 1
                case .insert(let s):
                    ins += s
                    i += 1
                case .keep:
                    break changeRun
                }
            }
            if !del.isEmpty {
                out += "-" + del + "\n"
            }
            if !ins.isEmpty {
                out += "+" + ins + "\n"
            }
        }
    }
    flushLine()
    // A CRLF line's carriage return is content, not a terminator: git
    // prints it as its own context line (` \r`). The fragment walk
    // stripped it with the terminator, so add it back here.
    if let cr = carriageReturn(newLine) {
        out += " " + cr + "\n"
    }
    out += "~\n"
    return out
}

/// The line's trailing carriage return when the line ends with CRLF, else
/// nil. In a CRLF file the `\r` is content, not part of the line feed.
private func carriageReturn(_ line: String) -> String? {
    let scalars = Array(line.unicodeScalars)
    guard scalars.count >= 2,
          scalars[scalars.count - 1] == UnicodeScalar(10),
          scalars[scalars.count - 2] == UnicodeScalar(13) else {
        return nil
    }
    return "\r"
}

/// The line's trailing terminator run (LF or CRLF), or nil when the line
/// has no newline.
private func lineTerminator(_ line: String) -> String? {
    let scalars = Array(line.unicodeScalars)
    guard let last = scalars.last, last == UnicodeScalar(10) else {
        return nil
    }
    var start = scalars.count - 1
    while start > 0 && isWordSpace(scalars[start - 1]) {
        start -= 1
    }
    return String(String.UnicodeScalarView(scalars[start...]))
}

/// Whether a scalar is whitespace for the word tokenizer (git's word-diff
/// whitespace class: space, tab, newline, carriage return, vertical tab,
/// form feed).
func isWordSpace(_ s: Unicode.Scalar) -> Bool {
    switch s {
    case " ", "\t", "\n", "\r", "\u{0B}", "\u{0C}":
        return true
    default:
        return false
    }
}