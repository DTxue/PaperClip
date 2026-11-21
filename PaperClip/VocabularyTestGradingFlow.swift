import PencilKit

extension VocabularyTestView {
    func finishTestEarly() {
        guard batches.indices.contains(currentBatchIndex),
              batches[currentBatchIndex].status == .answering else { return }

        dismissAnswerAdvanceUndo()
        isConfirmingEmptyAnswer = false
        isConfirmingTestExit = false

        let submittedDrawing = answerCanvasSession.snapshot(fallback: currentDrawing)
        currentDrawing = submittedDrawing
        let drawingIndex = batches[currentBatchIndex].drawings.count
        draftDrawingDataCache.set(
            DrawingDataSupport.data(from: submittedDrawing),
            for: VocabularyDraftDrawingKey(
                batchID: batches[currentBatchIndex].id,
                drawingIndex: drawingIndex
            )
        )
        batches[currentBatchIndex].drawings = VocabularyTestEarlyFinishPolicy.completedAnswers(
            submittedAnswers: batches[currentBatchIndex].drawings,
            currentAnswer: submittedDrawing,
            totalQuestionCount: batches[currentBatchIndex].cards.count,
            blankAnswer: PKDrawing()
        )
        batches[currentBatchIndex].answeredQuestionIDs = batches[currentBatchIndex].cards.compactMap {
            sessionQuestionID(for: $0.id)
        }
        let currentLayout = currentCanvasLayoutSnapshot()
        let fallbackLayout = batches[currentBatchIndex].drawingLayouts.last ?? currentLayout
        while batches[currentBatchIndex].drawingLayouts.count < batches[currentBatchIndex].drawings.count {
            batches[currentBatchIndex].drawingLayouts.append(fallbackLayout)
        }
        submitCurrentBatch()
    }

    func advanceQuestion() {
        guard batches.indices.contains(currentBatchIndex) else { return }
        dismissAnswerAdvanceUndo()
        isConfirmingEmptyAnswer = false
        let submittedDrawing = answerCanvasSession.snapshot(fallback: currentDrawing)
        currentDrawing = submittedDrawing
        let drawingIndex = batches[currentBatchIndex].drawings.count
        let isLastInBatch = currentIndex + 1 == batches[currentBatchIndex].cards.count
        guard let questionID = sessionQuestionID(for: currentCard?.id) else {
            alert = AppAlert(title: "无法保存当前题", message: "当前题目身份不完整，请先保留本页再重试。")
            return
        }
        let nextQuestionID = currentIndex + 1 < batches[currentBatchIndex].cards.count
            ? sessionQuestionID(for: batches[currentBatchIndex].cards[currentIndex + 1].id)
            : nil
        let undoTarget = VocabularyAnswerAdvancePolicy.undoTarget(
            batchIndex: currentBatchIndex,
            answeredQuestionIndex: currentIndex,
            drawingIndex: drawingIndex,
            questionID: questionID,
            nextQuestionID: nextQuestionID,
            isLastInBatch: isLastInBatch
        )
        let currentDrawingData = DrawingDataSupport.data(from: submittedDrawing)
        batches[currentBatchIndex].answeredQuestionIDs.append(questionID)
        batches[currentBatchIndex].drawings.append(submittedDrawing)
        batches[currentBatchIndex].drawingLayouts.append(currentCanvasLayoutSnapshot())
        draftDrawingDataCache.set(
            currentDrawingData,
            for: VocabularyDraftDrawingKey(
                batchID: batches[currentBatchIndex].id,
                drawingIndex: drawingIndex
            )
        )
        replaceCurrentDrawing(with: PKDrawing())
        if currentIndex + 1 < batches[currentBatchIndex].cards.count {
            currentIndex += 1
            if var session = sessionSnapshot {
                session.currentQuestionID = sessionQuestionID(for: currentCard?.id)
                sessionSnapshot = session
            }
            saveTestDraft()
            drawingAutoSaveAction.cancel()
            if let undoTarget {
                presentAnswerAdvanceUndo(undoTarget)
            }
        } else {
            submitCurrentBatch()
        }
    }

    func submitCurrentBatch() {
        drawingAutoSaveAction.cancel()
        saveTestDraft()
        startBatchGrading(batchIndex: currentBatchIndex)
    }

    func sessionQuestionID(for cardID: UUID?) -> UUID? {
        guard let cardID else { return nil }
        return sessionSnapshot?.questions.first(where: { $0.cardID == cardID })?.id
    }

    private func currentCanvasLayoutSnapshot() -> VocabularyTestCanvasLayout {
        let size = answerCanvasSession.canvasSize
        return VocabularyTestCanvasLayout(width: Double(size.width), height: Double(size.height))
    }
}
