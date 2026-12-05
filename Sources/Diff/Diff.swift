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
}

/// A tokenizer turns a piece of text into the sequence of elements a diff
/// runs over. Lines, words and characters are ready-made.
public protocol Tokenizer {
    associatedtype Element: Hashable
    func tokenize(_ text: String) -> [Element]
}

/// Splits text into lines, keeping the line terminators so that "no newline
/// at end of file" is preserved.
public struct LineTokenizer: Tokenizer {
    public init() {}
    public func tokenize(_ text: String) -> [String] {
        // Split on newlines but keep them attached to the line so a missing
        // final newline is visible.
        var lines: [String] = []
        var current = ""
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            current.append(ch)
            if ch == "\n" {
                lines.append(current)
                current = ""
            }
            index = text.index(after: index)
        }
        if !current.isEmpty {
            lines.append(current)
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
        algorithm: DiffAlgorithm = .myers
    ) throws -> EditScript<E> {
        let oldArr = Array(old)
        let newArr = Array(new)
        switch algorithm {
        case .myers, .gnu:
            return EditScript(operations: Myers.editScript(old: oldArr, new: newArr))
        case .patience, .histogram:
            throw DiffError.notImplemented("\(algorithm.rawValue) edit script")
        }
    }

    /// Compute a unified diff of `old` and `new` with `context` lines of
    /// surrounding context, using `algorithm`.
    ///
    /// Not implemented until M2.
    public static func unified(
        old: String,
        new: String,
        context: Int,
        algorithm: DiffAlgorithm,
        oldName: String = "a",
        newName: String = "b"
    ) throws -> String {
        throw DiffError.notImplemented("unified diff")
    }

    /// Compute a context diff of `old` and `new` with `context` lines of
    /// surrounding context, using `algorithm`.
    ///
    /// Not implemented until M2.
    public static func context(
        old: String,
        new: String,
        context: Int,
        algorithm: DiffAlgorithm,
        oldName: String = "a",
        newName: String = "b"
    ) throws -> String {
        throw DiffError.notImplemented("context diff")
    }
}
