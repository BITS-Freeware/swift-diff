/// A single edit operation in an edit script.
///
/// The edit script is the core value of a diff: a sequence of these that
/// transforms the old sequence into the new one. Every text format (unified,
/// context, word-diff) is built from an edit script.
public enum EditOperation<Element: Hashable>: Equatable {
    /// Keep `count` elements unchanged at this position.
    case keep(count: Int)
    /// Insert `count` elements from the new sequence.
    case insert(count: Int)
    /// Delete `count` elements from the old sequence.
    case delete(count: Int)
}

/// A complete edit script transforming one sequence into another.
public struct EditScript<Element: Hashable> {
    public var operations: [EditOperation<Element>]

    public init(operations: [EditOperation<Element>] = []) {
        self.operations = operations
    }

    /// An empty edit script (no changes).
    public static var empty: EditScript<Element> { EditScript() }
}
