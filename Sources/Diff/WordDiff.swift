import Foundation

/// Splits text into the tokens a word diff runs over: maximal runs of
/// whitespace and maximal runs of non-whitespace, in order.
///
/// Every scalar is its own character token, so a character diff runs over
/// the same machinery.
public struct WordTokenizer: Tokenizer {
    public init() {}

    public func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var currentIsSpace: Bool? = nil
        for scalar in text.unicodeScalars {
            let isSpace = isWhitespace(scalar)
            if let cs = currentIsSpace, cs == isSpace {
                current.unicodeScalars.append(scalar)
            } else {
                if !current.isEmpty { tokens.append(current) }
                current = String(Character(scalar))
                currentIsSpace = isSpace
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    /// Splits text into individual Unicode scalars, as strings.
    public static func characters(_ text: String) -> [String] {
        text.unicodeScalars.map { String(Character($0)) }
    }

    /// Whether a scalar is whitespace, matching git's word tokenizer:
    /// space, tab, newline, carriage return, vertical tab, and form feed.
    private func isWhitespace(_ s: Unicode.Scalar) -> Bool {
        switch s {
        case " ", "\t", "\n", "\r", "\u{0B}", "\u{0C}":
            return true
        default:
            return false
        }
    }
}

/// The output form of a word diff.
public enum WordDiffFormat: Sendable {
    /// Inline form: unchanged text bare, `[-old-]` for removed,
    /// `{+new+}` for added.
    case plain
    /// Porcelain form: one marker per line — a space for context, `-` for
    /// removed, `+` for added — and a bare `~` line after every changed
    /// line (each `~` closes one old line and one new line).
    case porcelain
}

/// The granularity of a word diff.
public enum WordDiffUnit: Sendable {
    /// Whitespace runs and non-whitespace runs (git's `--word-diff`).
    case words
    /// Individual Unicode scalars.
    case characters
}

public extension Diff {
    /// Compute a word diff of `old` and `new` in `format`, using
    /// `algorithm` for the line diff and `unit` for the token granularity.
    ///
    /// The line diff finds the changed regions; inside each region a word
    /// (or character) diff refines what changed. `plain` is git's
    /// `--word-diff` form, `porcelain` is `--word-diff=porcelain`.
    ///
    /// Word-diff hunks always carry three lines of context, like git.
    static func wordDiff(
        old: String,
        new: String,
        format: WordDiffFormat = .plain,
        unit: WordDiffUnit = .words,
        algorithm: DiffAlgorithm = .myers,
        oldName: String = "a",
        newName: String = "b"
    ) throws -> String {
        switch format {
        case .plain:
            return renderWordDiff(old: old, new: new, unit: unit,
                                  algorithm: algorithm, porcelain: false,
                                  oldName: oldName, newName: newName)
        case .porcelain:
            return renderWordDiff(old: old, new: new, unit: unit,
                                  algorithm: algorithm, porcelain: true,
                                  oldName: oldName, newName: newName)
        }
    }
}