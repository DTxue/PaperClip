import PencilKit

extension VocabularyTestView {
    func finishTestEarly() {
        guard batches.indices.contains(currentBatchIndex),
              batches[currentBatchIndex].status == .answering,
              storeCurrentAnswer() else { return }

        dismissAnswerAdvanceUndo()
        isConfirmingEmptyAnswer = false
        isConfirmingTestExit = false

        let previousBatch = batches[currentBatchIndex]
        var drawings: [PKDrawing] = []
        var layouts: [VocabularyTestCanvasLayout] = []
        var questionIDs: [UUID] = []
        let currentLayout = currentCanvasLayoutSnapshot()
        for index in previousBatch.cards.indices {
            guard let questionID = sessionQuestionID(for: previousBatch.cards[index].id) else { return }
            questionIDs.append(questionID)
            if previousBatch.answeredQuestionIDs.indices.contains(index),
               previousBatch.answeredQuestionIDs[index] == questionID,
               previousBatch.drawings.indices.contains(index) {
                drawings.append(previousBatch.drawings[index])
                layouts.append(previousBatch.drawingLayouts.indices.contains(index)
                    ? previousBatch.drawingLayouts[index] : currentLayout)
            } else {
                drawings.append(PKDrawing())
                layouts.append(currentLayout)
            }
        }
        batches[currentBatchIndex].drawings = drawings
        batches[currentBatchIndex].drawingLayouts = layouts
        batches[currentBatchIndex].answeredQuestionIDs = questionIDs
        isCheckingBatch = false
        submitCurrentBatch()
    }

    func advanceQuestion() {
        guard batches.indices.contains(currentBatchIndex) else { return }
        dismissAnswerAdvanceUndo()
        isConfirmingEmptyAnswer = false
        guard batches[currentBatchIndex].cards.indices.contains(currentIndex),
              let questionID = sessionQuestionID(for: currentCard?.id) else { return }
        let batchBeforeSave = batches[currentBatchIndex]
        let isLastInBatch = currentIndex + 1 == batchBeforeSave.cards.count
        let nextQuestionID = currentIndex + 1 < batches[currentBatchIndex].cards.count
            ? sessionQuestionID(for: batches[currentBatchIndex].cards[currentIndex + 1].id)
            : nil
        let wasSequentialAppend = currentIndex == batchBeforeSave.drawings.count
            && nextQuestionID.map { !batchBeforeSave.answeredQuestionIDs.contains($0) } == true
        let undoTarget = VocabularyAnswerAdvancePolicy.undoTarget(
            batchIndex: currentBatchIndex,
            answeredQuestionIndex: currentIndex,
            drawingIndex: currentIndex,
            questionID: questionID,
            nextQuestionID: nextQuestionID,
            isLastInBatch: isLastInBatch || !wasSequentialAppend
        )
        guard storeCurrentAnswer() else { return }
        if currentIndex + 1 < batches[currentBatchIndex].cards.count {
            currentIndex += 1
            if var session = sessionSnapshot {
                session.currentQuestionID = sessionQuestionID(for: currentCard?.id)
                sessionSnapshot = session
            }
            loadCurrentQuestionDrawing()
            saveTestDraft()
            drawingAutoSaveAction.cancel()
            if let undoTarget {
                presentAnswerAdvanceUndo(undoTarget)
            }
        } else {
            isCheckingBatch = true
            saveTestDraft()
        }
    }

    func submitCurrentBatch() {
        drawingAutoSaveAction.cancel()
        isCheckingBatch = false
        startBatchGrading(batchIndex: currentBatchIndex)
    }

    func sessionQuestionID(for cardID: UUID?) -> UUID? {
        guard let cardID else { return nil }
        return sessionSnapshot?.questions.first(where: { $0.cardID == cardID })?.id
    }

    func currentCanvasLayoutSnapshot() -> VocabularyTestCanvasLayout {
        let size = answerCanvasSession.canvasSize
        let safeSize = HandwritingRenderGeometry.canvasSize(recorded: size, inkBounds: currentDrawing.bounds)
        return VocabularyTestCanvasLayout(
            width: Double(safeSize.width),
            height: Double(safeSize.height)
        )
    }
}
