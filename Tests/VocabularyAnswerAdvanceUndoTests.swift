import Foundation

@main
struct VocabularyAnswerAdvanceUndoTests {
    static func main() {
        let previousID = UUID(uuidString: "80000000-0000-0000-0000-000000000001")!
        let nextID = UUID(uuidString: "80000000-0000-0000-0000-000000000002")!
        let wrongID = UUID(uuidString: "80000000-0000-0000-0000-000000000003")!
        let target = VocabularyAnswerAdvancePolicy.undoTarget(
            batchIndex: 0, answeredQuestionIndex: 0, drawingIndex: 0,
            questionID: previousID, nextQuestionID: nextID, isLastInBatch: false
        )!
        expect(target.canRestore(
            currentBatchIndex: 0, currentQuestionIndex: 1, currentQuestionID: nextID,
            currentAnswerHasInk: false, storedDrawingCount: 1,
            storedLayoutCount: 1, storedQuestionIDCount: 1
        ))
        expect(!target.canRestore(
            currentBatchIndex: 0, currentQuestionIndex: 1, currentQuestionID: wrongID,
            currentAnswerHasInk: false, storedDrawingCount: 1,
            storedLayoutCount: 1, storedQuestionIDCount: 1
        ))

        var questionIDs = [previousID]
        var drawings = ["stroke-data"]
        var layouts = ["800x600"]
        let restored = VocabularyAnswerAdvancePolicy.removeLastAnswerPair(
            expectedQuestionID: previousID,
            questionIDs: &questionIDs, drawings: &drawings, layouts: &layouts
        )
        expect(restored?.drawing == "stroke-data" && restored?.layout == "800x600")
        expect(questionIDs.isEmpty && drawings.isEmpty && layouts.isEmpty)

        questionIDs = [wrongID]
        drawings = ["wrong-stroke"]
        layouts = ["wrong-layout"]
        let mismatched = VocabularyAnswerAdvancePolicy.removeLastAnswerPair(
            expectedQuestionID: previousID,
            questionIDs: &questionIDs, drawings: &drawings, layouts: &layouts
        )
        expect(mismatched == nil && drawings == ["wrong-stroke"] && layouts == ["wrong-layout"])
        print("VocabularyAnswerAdvanceUndoTests: 3 passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        if !condition() { fatalError("expectation failed") }
    }
}
