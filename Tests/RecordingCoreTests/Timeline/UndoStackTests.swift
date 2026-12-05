import RecordingCore
import Testing

@Suite struct UndoStackTests {
    @Test func undoAndRedoWalkTheSnapshots() {
        var stack = UndoStack<Int>()
        #expect(!stack.canUndo && !stack.canRedo)
        stack.record(1)
        stack.record(2)
        let r1 = stack.undo(current: 3)
        #expect(r1 == 2)
        let r2 = stack.undo(current: 2)
        #expect(r2 == 1)
        let r3 = stack.undo(current: 1)
        #expect(r3 == nil)
        let r4 = stack.redo(current: 1)
        #expect(r4 == 2)
        let r5 = stack.redo(current: 2)
        #expect(r5 == 3)
        let r6 = stack.redo(current: 3)
        #expect(r6 == nil)
    }

    @Test func recordingClearsRedo() {
        var stack = UndoStack<Int>()
        stack.record(1)
        _ = stack.undo(current: 2)
        #expect(stack.canRedo)
        stack.record(1)
        #expect(!stack.canRedo)
    }

    @Test func keepsAtMostTheLimit() {
        var stack = UndoStack<Int>(limit: 100)
        for value in 0..<150 { stack.record(value) }
        #expect(stack.undoCount == 100)
        var current = 150
        var seen: [Int] = []
        while let previous = stack.undo(current: current) {
            seen.append(previous)
            current = previous
        }
        #expect(seen.first == 149)
        #expect(seen.last == 50)
    }

    @Test func theDefaultLimitIsAHundred() {
        #expect(UndoStack<Int>().limit == 100)
    }

    @Test func dropLastRemovesOnlyTheStepRecordedAtThatDepth() {
        var stack = UndoStack<Int>()
        stack.record(1)
        let depth = stack.undoCount
        stack.record(2)
        let r7 = stack.dropLast(ifDepth: depth)
        #expect(r7 == false)
        #expect(stack.undoCount == 2)
        let r8 = stack.dropLast(ifDepth: 2)
        #expect(r8)
        #expect(stack.undoCount == 1)
        let r9 = stack.undo(current: 9)
        #expect(r9 == 1)
    }

    @Test func rewriteChangesEverySnapshot() {
        var stack = UndoStack<Int>()
        stack.record(1)
        stack.record(2)
        _ = stack.undo(current: 3)
        stack.rewrite { $0 * 10 }
        let r10 = stack.redo(current: 20)
        #expect(r10 == 30)
        let r11 = stack.undo(current: 30)
        #expect(r11 == 20)
        let r12 = stack.undo(current: 20)
        #expect(r12 == 10)
    }
}
