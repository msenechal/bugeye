/// Whole-document undo (spec L4): each step is a snapshot of the document before one user action, at most `limit`.
public struct UndoStack<Document> {
    public let limit: Int
    private var past: [Document] = []
    private var future: [Document] = []
    /// Bumped by every record, undo and redo, so a token names one step at the top (final review I1).
    private var serial = 0
    private var topToken: Int?

    public init(limit: Int = 100) {
        self.limit = max(1, limit)
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    /// The undo steps held; also the depth `dropLast(ifDepth:)` compares.
    public var undoCount: Int { past.count }

    /// One step: `before` is the document as it was before the action. Clears redo; drops the oldest over the limit.
    /// Returns a token naming this step while it is the newest (`dropLast(ifToken:)`).
    @discardableResult
    public mutating func record(_ before: Document) -> Int {
        past.append(before)
        if past.count > limit { past.removeFirst(past.count - limit) }
        future.removeAll()
        serial += 1
        topToken = serial
        return serial
    }

    /// The document to show, or nil with nothing to undo.
    public mutating func undo(current: Document) -> Document? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        topToken = nil
        return previous
    }

    public mutating func redo(current: Document) -> Document? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        topToken = nil
        return next
    }

    /// Removes the newest step if it is the one `token` names, i.e. nothing was recorded, undone or redone since
    /// (L19, plan P6). A depth can't tell this at the limit (final review I1).
    @discardableResult
    public mutating func dropLast(ifToken token: Int) -> Bool {
        guard topToken == token, !past.isEmpty else { return false }
        past.removeLast()
        topToken = nil
        return true
    }

    /// Applies `change` to every undo and redo snapshot (L8, plan P7).
    public mutating func rewrite(_ change: (Document) -> Document) {
        past = past.map(change)
        future = future.map(change)
    }
}

extension UndoStack: Sendable where Document: Sendable {}
