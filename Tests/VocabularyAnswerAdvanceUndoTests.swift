import Foundation

@main
struct VocabularyAnswerAdvanceUndoTests {
    static func main() {
        expect(VocabularyAnsweringActionTitle.title(isLastInBatch: false) == "下一题")
        expect(VocabularyAnsweringActionTitle.title(isLastInBatch: true) == "检查本批")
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

        var storedIDs: [UUID] = []
        var storedDrawings: [String] = []
        var storedLayouts: [String] = []
        expect(VocabularyAnswerAdvancePolicy.storeAnswerPair(
            questionID: previousID, questionIndex: 0, drawing: "first", layout: "800x600",
            questionIDs: &storedIDs, drawings: &storedDrawings, layouts: &storedLayouts
        ))
        expect(VocabularyAnswerAdvancePolicy.storeAnswerPair(
            questionID: nextID, questionIndex: 1, drawing: "second", layout: "600x800",
            questionIDs: &storedIDs, drawings: &storedDrawings, layouts: &storedLayouts
        ))
        expect(VocabularyAnswerAdvancePolicy.storeAnswerPair(
            questionID: previousID, questionIndex: 0, drawing: "revised", layout: "1024x768",
            questionIDs: &storedIDs, drawings: &storedDrawings, layouts: &storedLayouts
        ))
        expect(storedIDs == [previousID, nextID])
        expect(storedDrawings == ["revised", "second"] && storedLayouts == ["1024x768", "600x800"])
        expect(!VocabularyAnswerAdvancePolicy.storeAnswerPair(
            questionID: wrongID, questionIndex: 0, drawing: "gap", layout: "bad",
            questionIDs: &storedIDs, drawings: &storedDrawings, layouts: &storedLayouts
        ))
        print("VocabularyAnswerAdvanceUndoTests: 4 passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        if !condition() { fatalError("expectation failed") }
    }
}
