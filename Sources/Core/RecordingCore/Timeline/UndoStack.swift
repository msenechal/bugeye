/// Whole-document undo (spec L4): each step is a snapshot of the document before one user action, at most `limit`.
public struct UndoStack<Document> {
    public let limit: Int
    private var past: [Document] = []
    private var future: [Document] = []

    public init(limit: Int = 100) {
        self.limit = max(1, limit)
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    /// The undo steps held; also the depth `dropLast(ifDepth:)` compares.
    public var undoCount: Int { past.count }

    /// One step: `before` is the document as it was before the action. Clears redo; drops the oldest over the limit.
    public mutating func record(_ before: Document) {
        past.append(before)
        if past.count > limit { past.removeFirst(past.count - limit) }
        future.removeAll()
    }

    /// The document to show, or nil with nothing to undo.
    public mutating func undo(current: Document) -> Document? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        return previous
    }

    public mutating func redo(current: Document) -> Document? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        return next
    }

    /// Removes the newest step if `undoCount` is `depth`, i.e. nothing was recorded since it (L19, plan P6).
    @discardableResult
    public mutating func dropLast(ifDepth depth: Int) -> Bool {
        guard depth > 0, past.count == depth else { return false }
        past.removeLast()
        return true
    }

    /// Applies `change` to every undo and redo snapshot (L8, plan P7).
    public mutating func rewrite(_ change: (Document) -> Document) {
        past = past.map(change)
        future = future.map(change)
    }
}

extension UndoStack: Sendable where Document: Sendable {}
