import Foundation

extension VocabularyTestView {
    func startBatchGrading(batchIndex: Int, retryPendingOnly: Bool = false) {
        guard batches.indices.contains(batchIndex) else { return }
        let previousBatch = batches[batchIndex]
        guard previousBatch.drawings.count == previousBatch.cards.count,
              previousBatch.answeredQuestionIDs.count == previousBatch.cards.count else {
            alert = AppAlert(title: "无法开始批阅", message: "本批答案与题目未能对应，请先保存进度。")
            return
        }
        let visibleAnswers = previousBatch.drawings.map(DrawingDataSupport.hasInk)
        let selectedQuestionOffsets = retryPendingOnly
            ? VocabularyTestGradingRetryPolicy.pendingQuestionOffsets(
                existingResult: previousBatch.result,
                hasVisibleAnswers: visibleAnswers,
                supportsRecognitionRetry: !previousBatch.cards.isEmpty
                    && !(sessionSnapshot?.deckKind == VocabularyDeckKind.dictationOther.rawValue)
            )
            : Array(previousBatch.cards.indices)
        guard !selectedQuestionOffsets.isEmpty else { return }

        batches[batchIndex].status = .grading
        batches[batchIndex].submissionVersion += 1
        batches[batchIndex].errorMessage = nil
        isCheckingBatch = false
        guard saveTestDraft() else {
            batches[batchIndex] = previousBatch
            isCheckingBatch = previousBatch.status == .answering
            return
        }

        let batchID = previousBatch.id
        let taskContext = gradingTaskStore.prepareTask(batchID: batchID)
        activeDurationTracker.pause()
        let selectedCards = selectedQuestionOffsets.map { previousBatch.cards[$0] }
        let selectedDrawings = selectedQuestionOffsets.map { previousBatch.drawings[$0] }
        let selectedLayouts = selectedQuestionOffsets.compactMap { previousBatch.drawingLayouts.indices.contains($0) ? previousBatch.drawingLayouts[$0] : nil }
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
                canvasSizes: selectedLayouts.map { CGSize(width: $0.width, height: $0.height) },
                cards: selectedCards.map {
                    VocabularyHandwritingGradingCard(
                        term: $0.term,
                        definition: $0.definition,
                        englishDefinition: $0.englishDefinition,
                        alternativeAnswersText: $0.alternativeAnswersText
                    )
                },
                drawings: selectedDrawings,
                questionIndices: selectedQuestionOffsets
            ),
            callbacks: VocabularyBatchGradingCallbacks(
                isCurrent: { context, batchID, batchIndex in
                    isCurrentGradingTask(sessionID: context.sessionID, taskID: context.taskID, batchID: batchID, batchIndex: batchIndex)
                },
                finishSuccess: { batchIndex, images, result, context in
                    let old = batches[batchIndex]
                    var mergedImages = old.renderedImages
                    if mergedImages.count != old.cards.count { mergedImages = Array(repeating: nil, count: old.cards.count) }
                    for (offset, questionIndex) in selectedQuestionOffsets.enumerated() where images.indices.contains(offset) {
                        mergedImages[questionIndex] = images[offset]
                    }
                    batches[batchIndex].renderedImages = mergedImages
                    batches[batchIndex].result = VocabularyTestGradingRetryPolicy.merge(
                        existingResult: old.result,
                        retriedItems: result.items,
                        targetQuestionOffsets: selectedQuestionOffsets,
                        totalQuestionCount: old.cards.count
                    )
                    batches[batchIndex].status = .graded
                    batches[batchIndex].errorMessage = nil
                    if var session = sessionSnapshot { session.resultVersion += 1; sessionSnapshot = session }
                    if saveTestDraft() {
                        finishSessionIfReady()
                    }
                    clearGradingTask(batchID: batches[batchIndex].id, taskID: context.taskID)
                },
                finishFailure: { batchIndex, images, errorMessage, context in
                    if previousBatch.result != nil {
                        batches[batchIndex].status = .graded
                        batches[batchIndex].errorMessage = errorMessage
                        alert = AppAlert(title: "识别重试失败", message: errorMessage)
                    } else {
                        batches[batchIndex].status = .failed
                        batches[batchIndex].errorMessage = errorMessage
                    }
                    _ = saveTestDraft()
                    clearGradingTask(batchID: batches[batchIndex].id, taskID: context.taskID)
                },
                clearTask: clearGradingTask
            )
        )
        gradingTaskStore.setTask(task, batchID: batchID, taskID: taskContext.taskID)
    }

    func restartGradingSession() { gradingTaskStore.restart() }
    func cancelGradingTasks() { gradingTaskStore.cancelAll() }

    func isCurrentGradingTask(sessionID: UUID, taskID: UUID, batchID: Int, batchIndex: Int) -> Bool {
        gradingTaskStore.isCurrent(sessionID: sessionID, taskID: taskID, batchID: batchID)
            && batches.indices.contains(batchIndex) && batches[batchIndex].id == batchID
    }

    func clearGradingTask(batchID: Int, taskID: UUID) { gradingTaskStore.clear(batchID: batchID, taskID: taskID) }
}
