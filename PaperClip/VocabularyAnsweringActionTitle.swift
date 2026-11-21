import Foundation

enum VocabularyAnsweringActionTitle {
    static func title(isLastInBatch: Bool) -> String {
        isLastInBatch ? "检查本批" : "下一题"
    }
}

enum VocabularyAnswerAdvancePolicy {
    static let undoDuration: Duration = .seconds(3)

    static func requiresConfirmation(hasInk: Bool) -> Bool {
        !hasInk
    }

    static func undoTarget(
        batchIndex: Int,
        answeredQuestionIndex: Int,
        drawingIndex: Int,
        questionID: UUID,
        nextQuestionID: UUID?,
        isLastInBatch: Bool
    ) -> VocabularyAnswerAdvanceUndoTarget? {
        guard !isLastInBatch, let nextQuestionID else { return nil }
        return VocabularyAnswerAdvanceUndoTarget(
            batchIndex: batchIndex,
            answeredQuestionIndex: answeredQuestionIndex,
            drawingIndex: drawingIndex,
            questionID: questionID,
            nextQuestionID: nextQuestionID
        )
    }

    static func removeLastAnswerPair<Drawing, Layout>(
        expectedQuestionID: UUID,
        questionIDs: inout [UUID],
        drawings: inout [Drawing],
        layouts: inout [Layout]
    ) -> (drawing: Drawing, layout: Layout)? {
        guard questionIDs.count == drawings.count,
              drawings.count == layouts.count,
              questionIDs.last == expectedQuestionID,
              let drawing = drawings.last,
              let layout = layouts.last else { return nil }
        questionIDs.removeLast()
        drawings.removeLast()
        layouts.removeLast()
        return (drawing, layout)
    }

    static func storeAnswerPair<Drawing, Layout>(
        questionID: UUID,
        questionIndex: Int,
        drawing: Drawing,
        layout: Layout,
        questionIDs: inout [UUID],
        drawings: inout [Drawing],
        layouts: inout [Layout]
    ) -> Bool {
        guard questionIndex >= 0,
              questionIDs.count == drawings.count,
              drawings.count == layouts.count else { return false }
        if let existingIndex = questionIDs.firstIndex(of: questionID) {
            guard existingIndex == questionIndex else { return false }
            drawings[existingIndex] = drawing
            layouts[existingIndex] = layout
            return true
        }
        guard questionIndex == questionIDs.count else { return false }
        questionIDs.append(questionID)
        drawings.append(drawing)
        layouts.append(layout)
        return true
    }
}

enum VocabularyTestEarlyFinishPolicy {
    static func completedAnswers<Answer>(
        submittedAnswers: [Answer],
        currentAnswer: Answer,
        totalQuestionCount: Int,
        blankAnswer: @autoclosure () -> Answer
    ) -> [Answer] {
        guard totalQuestionCount > 0 else { return [] }

        var answers = Array(submittedAnswers.prefix(totalQuestionCount - 1))
        answers.append(currentAnswer)
        while answers.count < totalQuestionCount {
            answers.append(blankAnswer())
        }
        return answers
    }
}

struct VocabularyAnswerAdvanceUndoTarget: Equatable {
    let batchIndex: Int
    let answeredQuestionIndex: Int
    let drawingIndex: Int
    let questionID: UUID
    let nextQuestionID: UUID

    func canRestore(
        currentBatchIndex: Int,
        currentQuestionIndex: Int,
        currentQuestionID: UUID?,
        currentAnswerHasInk: Bool,
        storedDrawingCount: Int,
        storedLayoutCount: Int,
        storedQuestionIDCount: Int
    ) -> Bool {
        batchIndex == currentBatchIndex
            && currentQuestionIndex == answeredQuestionIndex + 1
            && currentQuestionID == nextQuestionID
            && !currentAnswerHasInk
            && storedDrawingCount == storedLayoutCount
            && storedDrawingCount == storedQuestionIDCount
            && drawingIndex == storedDrawingCount - 1
    }
}
