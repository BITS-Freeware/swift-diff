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

/// Reorders an edit script into git's canonical form: within each maximal
/// run of consecutive change operations (insert/delete), all deletions come
/// before all insertions. This is the order git and GNU diff print a
/// substitution (the `-` lines before the `+` lines).
///
/// The reordering is safe: it does not change the edit distance, the number
/// of old/new elements consumed, or the result of applying the script (a
/// delete is a no-op when applying, and an insert always appends the next
/// `count` new elements regardless of where it sits in the run).
public func normalize<E: Hashable>(_ script: EditScript<E>) -> EditScript<E> {
    var ops: [EditOperation<E>] = []
    var i = 0
    let src = script.operations
    while i < src.count {
        if case .keep(let c) = src[i], c > 0 {
            ops.append(src[i])
            i += 1
            continue
        }
        // Collect a maximal run of change operations. A `keep 0` is a no-op
        // that does not break the run: it carries no lines and separating a
        // change run on it would leave adjacent insert/delete pairs unmerged,
        // which breaks both the body ordering (git prints `-` before `+`) and
        // the hunk range computation.
        var deletes = 0
        var inserts = 0
        var inRun = true
        while i < src.count && inRun {
            switch src[i] {
            case .delete(let c):
                deletes += c
                i += 1
            case .insert(let c):
                inserts += c
                i += 1
            case .keep(let c) where c == 0:
                i += 1  // no-op: skip and keep collecting
            case .keep:
                inRun = false  // a real keep ends the run
            }
        }
        if deletes > 0 { ops.append(.delete(count: deletes)) }
        if inserts > 0 { ops.append(.insert(count: inserts)) }
    }
    return EditScript(operations: ops)
}
