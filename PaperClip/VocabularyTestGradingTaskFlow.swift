import Foundation

extension VocabularyTestView {
    func startBatchGrading(batchIndex: Int) {
        guard batches.indices.contains(batchIndex) else { return }
        let batchID = batches[batchIndex].id
        let taskContext = gradingTaskStore.prepareTask(batchID: batchID)
        activeDurationTracker.pause()
        batches[batchIndex].status = .grading
        batches[batchIndex].errorMessage = nil
        batches[batchIndex].result = nil
        batches[batchIndex].renderedImages = []
        saveTestDraft()

        let task = VocabularyBatchGradingRunner.makeTask(
            request: VocabularyBatchGradingRequest(
                batchIndex: batchIndex,
                batchID: batchID,
                context: taskContext,
                kind: handwritingTestKind,
                isChinese: sessionSnapshot?.deckKind == VocabularyDeckKind.dictationChinese.rawValue,
                requiresManualConfirmation: sessionSnapshot?.deckKind == VocabularyDeckKind.dictationOther.rawValue,
                usesChineseCharacterByCharacterRecognition: sessionSnapshot?.usesChineseCharacterByCharacterRecognition
                    ?? usesChineseCharacterByCharacterRecognition,
                usesLocalChineseRecognition: sessionSnapshot?.usesLocalChineseRecognition ?? usesLocalChineseRecognition,
                matchPolicy: sessionSnapshot?.matchPolicy ?? .spelling,
                canvasSizes: batchCanvasSizes(for: batches[batchIndex]),
                cards: batches[batchIndex].cards.map {
                    VocabularyHandwritingGradingCard(
                        term: $0.term,
                        definition: $0.definition,
                        englishDefinition: $0.englishDefinition,
                        alternativeAnswersText: $0.alternativeAnswersText
                    )
                },
                drawings: batches[batchIndex].drawings
            ),
            callbacks: VocabularyBatchGradingCallbacks(
                isCurrent: { context, batchID, batchIndex in
                    isCurrentGradingTask(
                        sessionID: context.sessionID,
                        taskID: context.taskID,
                        batchID: batchID,
                        batchIndex: batchIndex
                    )
                },
                finishSuccess: { batchIndex, images, result, context in
                    batches[batchIndex].renderedImages = images
                    batches[batchIndex].result = result
                    batches[batchIndex].status = .graded
                    batches[batchIndex].errorMessage = nil
                    if var session = sessionSnapshot {
                        session.resultVersion += 1
                        sessionSnapshot = session
                    }
                    finishSessionIfReady()
                    clearGradingTask(
                        batchID: batches[batchIndex].id,
                        taskID: context.taskID
                    )
                },
                finishFailure: { batchIndex, images, errorMessage, context in
                    batches[batchIndex].renderedImages = images
                    batches[batchIndex].status = .failed
                    batches[batchIndex].errorMessage = errorMessage
                    clearGradingTask(
                        batchID: batches[batchIndex].id,
                        taskID: context.taskID
                    )
                },
                clearTask: clearGradingTask
            )
        )
        gradingTaskStore.setTask(task, batchID: batchID, taskID: taskContext.taskID)
    }

    func restartGradingSession() {
        gradingTaskStore.restart()
    }

    func cancelGradingTasks() {
        gradingTaskStore.cancelAll()
    }

    func isCurrentGradingTask(
        sessionID: UUID,
        taskID: UUID,
        batchID: Int,
        batchIndex: Int
    ) -> Bool {
        gradingTaskStore.isCurrent(
            sessionID: sessionID,
            taskID: taskID,
            batchID: batchID
        )
            && batches.indices.contains(batchIndex)
            && batches[batchIndex].id == batchID
    }

    func clearGradingTask(batchID: Int, taskID: UUID) {
        gradingTaskStore.clear(batchID: batchID, taskID: taskID)
    }

    private func batchCanvasSizes(for batch: VocabularyTestBatch) -> [CGSize] {
        let fallback = answerCanvasSession.canvasSize
        return batch.drawings.indices.map { index in
            guard batch.drawingLayouts.indices.contains(index), batch.drawingLayouts[index].isUsable else {
                return fallback
            }
            let layout = batch.drawingLayouts[index]
            return CGSize(width: layout.width, height: layout.height)
        }
    }

}
