import Foundation

/// The diff algorithm to use.
public enum DiffAlgorithm: String, CaseIterable, Sendable {
    case myers
    case patience
    case histogram
    /// GNU diff's default (Myers with GNU's heuristics).
    case gnu
}

/// Errors thrown by the diff API.
public enum DiffError: Error, Equatable {
    /// The requested feature is not implemented yet.
    case notImplemented(String)
    /// The input is invalid.
    case invalidInput(String)
    /// The edit distance between the two inputs passed `maxEditDistance`,
    /// so the search stopped instead of running to completion. See
    /// `docs/decisions/0003-edit-distance-cap.md`.
    case editDistanceExceeded(cap: Int)
}

/// A tokenizer turns a piece of text into the sequence of elements a diff
/// runs over. Lines, words and characters are ready-made.
public protocol Tokenizer {
    associatedtype Element: Hashable
    func tokenize(_ text: String) -> [Element]
}

/// Splits text into lines, keeping the line terminators so that "no newline
/// at end of file" is preserved.
///
/// Splits on the line-feed scalar (0x0A) only. A carriage return that
/// precedes the line feed (CRLF) stays attached to the line, so CRLF files
/// produce lines ending in `\r\n`. Iterating over Unicode scalars rather than
/// Characters is deliberate: Swift treats `\r\n` as a single grapheme cluster,
/// so a Character-based scan would never see the line feed.
public struct LineTokenizer: Tokenizer {
    public init() {}
    public func tokenize(_ text: String) -> [String] {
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
}

/// The main diff entry point.
public enum Diff {
    /// Compute the edit script transforming `old` into `new` using
    /// `algorithm`.
    ///
    /// The edit script is the core value of a diff: a sequence of keep,
    /// insert and delete operations. Every text format (unified, context,
    /// word-diff) is built from it.
    public static func editScript<E: Hashable>(
        old: some Collection<E>,
        new: some Collection<E>,
        algorithm: DiffAlgorithm = .myers,
        minimal: Bool = false,
        maxEditDistance: Int? = nil
    ) throws -> EditScript<E> {
        let oldArr = Array(old)
        let newArr = Array(new)
        // Compaction (spec §6) is a line-based pass: the indent heuristic
        // reads line text, so it only applies to String (line) diffs, and
        // only to the three git algorithms (not GNU diff). For those it runs
        // after the algorithm's flags and before the script is built.
        if E.self == String.self, algorithm != .gnu {
            let oldLines = oldArr as! [String]
            let newLines = newArr as! [String]
            // EditOperation's cases carry only Ints, so a String script and
            // an E script are structurally identical; map to retype.
            func retype(_ ops: [EditOperation<String>]) -> [EditOperation<E>] {
                ops.map { op in
                    switch op {
                    case .keep(let c): return .keep(count: c)
                    case .insert(let c): return .insert(count: c)
                    case .delete(let c): return .delete(count: c)
                    }
                }
            }
            switch algorithm {
            case .myers:
                var (c1, c2) = try Myers.flags(old: oldLines, new: newLines,
                                               minimal: minimal,
                                               maxEditDistance: maxEditDistance)
                Compaction.run(old: oldLines, new: newLines, changed1: &c1, changed2: &c2)
                return EditScript(operations: retype(ScriptBuilder.buildScript(changed1: c1, changed2: c2, old: oldLines, new: newLines)))
            case .patience:
                var (c1, c2) = PatienceSearch.flags(old: oldLines, new: newLines)
                Compaction.run(old: oldLines, new: newLines, changed1: &c1, changed2: &c2)
                return EditScript(operations: retype(ScriptBuilder.buildScript(changed1: c1, changed2: c2, old: oldLines, new: newLines)))
            case .histogram:
                var (c1, c2) = Histogram.flags(old: oldLines, new: newLines)
                Compaction.run(old: oldLines, new: newLines, changed1: &c1, changed2: &c2)
                return EditScript(operations: retype(ScriptBuilder.buildScript(changed1: c1, changed2: c2, old: oldLines, new: newLines)))
            case .gnu:
                break
            }
        }
        switch algorithm {
        case .myers, .gnu:
            return EditScript(operations: try Myers.editScript(old: oldArr, new: newArr,
                                                               minimal: minimal,
                                                               maxEditDistance: maxEditDistance))
        case .patience:
            return EditScript(operations: PatienceSearch.editScript(old: oldArr, new: newArr))
        case .histogram:
            return EditScript(operations: Histogram.editScript(old: oldArr, new: newArr))
        }
    }

    /// Compute a unified diff of `old` and `new` with `context` lines of
    /// surrounding context, using `algorithm`.
    ///
    /// For `.gnu` the output uses GNU diff's file headers; for the other
    /// algorithms it uses git's headers (`diff --git`, `index`, `--- a/`,
    /// `+++ b/`). The hunk layout (context, merging, `\ No newline` markers)
    /// matches git and GNU diff byte for byte.
    public static func unified(
        old: String,
        new: String,
        context: Int,
        algorithm: DiffAlgorithm,
        oldName: String = "a",
        newName: String = "b"
    ) throws -> String {
        let script = normalize(try editScript(old: LineTokenizer().tokenize(old),
                                    new: LineTokenizer().tokenize(new),
                                    algorithm: algorithm))
        let oldLines = LineTokenizer().tokenize(old)
        let newLines = LineTokenizer().tokenize(new)
        let style: UnifiedStyle = (algorithm == .gnu) ? .gnu : .git
        return renderUnified(old: oldLines, new: newLines, script: script,
                             context: context, style: style,
                             oldName: oldName, newName: newName)
    }

    /// Compute a context diff of `old` and `new` with `context` lines of
    /// surrounding context, using `algorithm`.
    ///
    /// Only GNU diff's context format is produced (the `.gnu` algorithm).
    public static func context(
        old: String,
        new: String,
        context: Int,
        algorithm: DiffAlgorithm,
        oldName: String = "a",
        newName: String = "b"
    ) throws -> String {
        guard algorithm == .gnu else {
            throw DiffError.notImplemented("context diff for \(algorithm.rawValue)")
        }
        let script = normalize(try editScript(old: LineTokenizer().tokenize(old),
                                    new: LineTokenizer().tokenize(new),
                                    algorithm: algorithm))
        let oldLines = LineTokenizer().tokenize(old)
        let newLines = LineTokenizer().tokenize(new)
        return renderContext(old: oldLines, new: newLines, script: script,
                             context: context, oldName: oldName, newName: newName)
    }
}
