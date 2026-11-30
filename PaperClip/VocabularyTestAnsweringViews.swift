import SwiftUI
import PencilKit

extension VocabularyTestView {
    @ViewBuilder
    func regularSessionView(_ snapshot: VocabularyTestViewSnapshot) -> some View {
        if isCheckingBatch, let batch = activeBatch {
            VocabularyTestBatchCheckView(
                batch: batch,
                onSelectQuestion: selectQuestionFromCheck,
                onReturnToAnswering: returnToLastQuestion,
                onSubmitBatch: submitCurrentBatch
            )
        } else if let batch = activeBatch {
            switch batch.status {
            case .grading:
                VocabularyTestGradingView(
                    message: deck.kind == .dictationChinese
                        ? usesLocalChineseRecognition ? "正在本机识别中文笔迹…" : "AI 正在识别中文笔迹…"
                        : handwritingTestKind.gradingMessage
                )
            case .graded:
                let sessionIsComplete = snapshot.totalQuestionCount > 0
                    && snapshot.completedQuestionCount == snapshot.totalQuestionCount
                let completedCardIDs = completedQuestionIDs(in: batches)
                let pendingCardIDs = pendingReviewCardIDs(in: batches)
                let completedIDs = Set(sessionSnapshot?.questions.compactMap {
                    completedCardIDs.contains($0.cardID) ? $0.id : nil
                } ?? [])
                let pendingIDs = Set(sessionSnapshot?.questions.compactMap {
                    pendingCardIDs.contains($0.cardID) ? $0.id : nil
                } ?? [])
                let hasAvailableNextBatch = sessionSnapshot.map {
                    VocabularyTestBatchSelection.make(
                        frozenQuestionIDs: $0.questions.map(\.id),
                        completedQuestionIDs: completedIDs,
                        pendingReviewQuestionIDs: pendingIDs,
                        percent: .all
                    ).selectableQuestionCount > 0
                } ?? false
                let questions = sessionIsComplete
                    ? finalGradedQuestions()
                    : VocabularyTestBatchProjection.makeGradedQuestions(from: batch)
                VocabularyTestResultsView(
                    title: didRecordSession ? handwritingTestKind.completionTitle
                        : sessionIsComplete ? "成绩待保存" : "本批批阅结果",
                    handwritingTestKind: handwritingTestKind,
                    questions: questions,
                    enlargedImage: $enlargedImage,
                    onContinue: {
                        if didRecordSession {
                            startNewTestSession()
                        } else if sessionIsComplete {
                            if saveTestDraft() { finishSessionIfReady() }
                        } else {
                            guard saveTestDraft(), finishSessionIfReady() else { return }
                            selectedBatchPercent = nil
                            isPreparingNextBatch = true
                        }
                    },
                    onRetryRecognition: { startBatchGrading(batchIndex: currentBatchIndex, retryPendingOnly: true) },
                    onShowPendingReview: pendingReviewBatchLocation(in: batches) == nil
                        ? nil : { showPendingReviewQuestion() },
                    onAIReport: didRecordSession ? { isShowingAIReport = true } : nil,
                    reviewVersion: sessionSnapshot?.resultVersion ?? 0,
                    onManualReview: { batchID, submissionVersion, cardID, version, isCorrect in
                        recordManualReview(batchID: batchID, submissionVersion: submissionVersion,
                                           cardID: cardID, expectedVersion: version, isCorrect: isCorrect)
                    },
                    continueTitle: didRecordSession ? "开始新测验"
                        : sessionIsComplete ? "重试保存" : "继续下一批",
                    showsContinueAction: didRecordSession || sessionIsComplete || hasAvailableNextBatch
                )
            case .failed:
                VocabularyTestErrorView(message: batch.errorMessage ?? "请稍后重试。") {
                    startBatchGrading(
                        batchIndex: currentBatchIndex,
                        retryPendingOnly: batch.result != nil
                    )
                }
            case .answering:
                answeringView()
            }
        } else {
            setupView(snapshot)
        }
    }

    func finalGradedQuestions() -> [VocabularyGradedQuestion] {
        var latestByCardID: [UUID: VocabularyGradedQuestion] = [:]
        for batch in batches where batch.status == .graded {
            for question in VocabularyTestBatchProjection.makeGradedQuestions(from: batch) {
                guard let item = question.item else { continue }
                let unresolvedComment = ["未作答", "未识别到答案", "批改结果缺失", "标准答案缺失"]
                    .contains(item.comment) || item.comment.hasPrefix("识别失败：")
                guard item.isCorrect || item.comment == "人工复核错误"
                    || (!unresolvedComment && !item.recognizedText.isEmpty) else { continue }
                latestByCardID[question.card.id] = question
            }
        }
        return latestByCardID.values.sorted { $0.globalIndex < $1.globalIndex }
    }

    func recordManualReview(batchID: Int, submissionVersion: Int, cardID: UUID, expectedVersion: Int, isCorrect: Bool) {
        guard sessionSnapshot?.resultVersion == expectedVersion,
              let batchIndex = batches.firstIndex(where: { $0.id == batchID && $0.status == .graded }),
              batches[batchIndex].submissionVersion == submissionVersion,
              let localIndex = batches[batchIndex].cards.firstIndex(where: { $0.id == cardID }),
              batches[batchIndex].drawings.indices.contains(localIndex),
              DrawingDataSupport.hasInk(batches[batchIndex].drawings[localIndex]),
              let result = batches[batchIndex].result else { return }
        let itemIndex = localIndex + 1
        guard result.items.contains(where: { $0.index == itemIndex && $0.comment.hasPrefix("识别失败：") }) else { return }
        let revisedItems = result.items.map { item in
            guard item.index == itemIndex else { return item }
            return VocabularyGradingItem(
                index: item.index,
                isCorrect: isCorrect,
                comment: isCorrect ? "人工复核正确" : "人工复核错误",
                recognizedText: item.recognizedText
            )
        }
        let previousResult = batches[batchIndex].result
        batches[batchIndex].result = VocabularyGradingResult(items: revisedItems)
        if var session = sessionSnapshot {
            session.resultVersion += 1
            sessionSnapshot = session
        }
        guard saveTestDraft() else {
            batches[batchIndex].result = previousResult
            if var session = sessionSnapshot { session.resultVersion = expectedVersion; sessionSnapshot = session }
            return
        }
        finishSessionIfReady()
    }

    func answeringView() -> some View {
        VocabularyTestAnsweringContentView(
            handwritingTestKind: handwritingTestKind,
            usesChineseCharacterByCharacterRecognition: sessionSnapshot?.usesChineseCharacterByCharacterRecognition
                ?? usesChineseCharacterByCharacterRecognition,
            activeBatch: activeBatch,
            currentIndex: currentIndex,
            completedQuestionCount: completedQuestionIDs(in: batches).count,
            totalQuestionCount: sessionSnapshot?.questions.count ?? 0,
            currentCard: currentCard,
            currentDrawing: $currentDrawing,
            answerCanvasSession: answerCanvasSession,
            currentDrawingReloadToken: currentDrawingReloadToken
        )
    }

    var currentCard: VocabularyCard? {
        guard let batch = activeBatch, batch.cards.indices.contains(currentIndex) else { return nil }
        return batch.cards[currentIndex]
    }

    func requestAdvanceQuestion() {
        let drawing = answerCanvasSession.snapshot(fallback: currentDrawing, reloadToken: currentDrawingReloadToken)
        currentDrawing = drawing
        guard !VocabularyAnswerAdvancePolicy.requiresConfirmation(
            hasInk: DrawingDataSupport.hasInk(drawing)
        ) else {
            isConfirmingEmptyAnswer = true
            return
        }
        advanceQuestion()
    }

    func moveToPreviousQuestion() {
        guard currentIndex > 0,
              batches.indices.contains(currentBatchIndex),
              batches[currentBatchIndex].status == .answering,
              storeCurrentAnswer() else { return }
        dismissAnswerAdvanceUndo()
        currentIndex -= 1
        loadCurrentQuestionDrawing()
        saveTestDraft()
    }

    func selectQuestionFromCheck(_ index: Int) {
        guard batches.indices.contains(currentBatchIndex),
              batches[currentBatchIndex].cards.indices.contains(index) else { return }
        isCheckingBatch = false
        currentIndex = index
        loadCurrentQuestionDrawing()
        saveTestDraft()
    }

    func returnToLastQuestion() {
        guard let batch = activeBatch, !batch.cards.isEmpty else { return }
        isCheckingBatch = false
        currentIndex = batch.cards.count - 1
        loadCurrentQuestionDrawing()
        saveTestDraft()
    }

    @discardableResult
    func storeCurrentAnswer() -> Bool {
        guard batches.indices.contains(currentBatchIndex),
              let card = currentCard,
              let questionID = sessionQuestionID(for: card.id) else { return false }
        let drawing = answerCanvasSession.snapshot(fallback: currentDrawing, reloadToken: currentDrawingReloadToken)
        currentDrawing = drawing
        var batch = batches[currentBatchIndex]
        let drawingIndex = currentIndex
        guard VocabularyAnswerAdvancePolicy.storeAnswerPair(
            questionID: questionID,
            questionIndex: drawingIndex,
            drawing: drawing,
            layout: currentCanvasLayoutSnapshot(),
            questionIDs: &batch.answeredQuestionIDs,
            drawings: &batch.drawings,
            layouts: &batch.drawingLayouts
        ) else {
            alert = AppAlert(title: "无法保存当前题", message: "题目与笔迹顺序不一致，请先保存进度再重试。")
            return false
        }
        draftDrawingDataCache.set(
            DrawingDataSupport.data(from: drawing),
            for: VocabularyDraftDrawingKey(batchID: batch.id, drawingIndex: drawingIndex)
        )
        batches[currentBatchIndex] = batch
        return true
    }

    func loadCurrentQuestionDrawing() {
        guard let batch = activeBatch,
              batch.cards.indices.contains(currentIndex),
              let questionID = sessionQuestionID(for: batch.cards[currentIndex].id),
              batch.answeredQuestionIDs.indices.contains(currentIndex),
              batch.answeredQuestionIDs[currentIndex] == questionID,
              batch.drawings.indices.contains(currentIndex) else {
            replaceCurrentDrawing(with: PKDrawing())
            return
        }
        let layout = batch.drawingLayouts.indices.contains(currentIndex) ? batch.drawingLayouts[currentIndex] : nil
        replaceCurrentDrawing(with: batch.drawings[currentIndex], layout: layout)
    }

    func undoLastAnswerAdvance() {
        guard let target = answerAdvanceUndoTarget,
              batches.indices.contains(target.batchIndex),
              batches[target.batchIndex].status == .answering else {
            dismissAnswerAdvanceUndo()
            return
        }

        let currentAnswer = answerCanvasSession.snapshot(fallback: currentDrawing, reloadToken: currentDrawingReloadToken)
        currentDrawing = currentAnswer
        guard target.canRestore(
            currentBatchIndex: currentBatchIndex,
            currentQuestionIndex: currentIndex,
            currentQuestionID: sessionQuestionID(for: currentCard?.id),
            currentAnswerHasInk: DrawingDataSupport.hasInk(currentAnswer),
            storedDrawingCount: batches[target.batchIndex].drawings.count,
            storedLayoutCount: batches[target.batchIndex].drawingLayouts.count,
            storedQuestionIDCount: batches[target.batchIndex].answeredQuestionIDs.count
        ) else {
            return
        }

        var batch = batches[target.batchIndex]
        guard let restored = VocabularyAnswerAdvancePolicy.removeLastAnswerPair(
            expectedQuestionID: target.questionID,
            questionIDs: &batch.answeredQuestionIDs,
            drawings: &batch.drawings,
            layouts: &batch.drawingLayouts
        ) else { return }
        batches[target.batchIndex] = batch
        let cacheKey = VocabularyDraftDrawingKey(
            batchID: batches[target.batchIndex].id,
            drawingIndex: target.drawingIndex
        )
        draftDrawingDataCache.removeValue(for: cacheKey)
        dismissAnswerAdvanceUndo()
        currentIndex = target.answeredQuestionIndex
        if var session = sessionSnapshot {
            session.currentQuestionID = target.questionID
            session.currentCanvasLayout = restored.layout
            sessionSnapshot = session
        }
        replaceCurrentDrawing(with: restored.drawing, layout: restored.layout)
    }

    func dismissAnswerAdvanceUndo() {
        answerAdvanceUndoDismissAction.cancel()
        answerAdvanceUndoTarget = nil
    }

    func presentAnswerAdvanceUndo(_ target: VocabularyAnswerAdvanceUndoTarget) {
        answerAdvanceUndoTarget = target
        answerAdvanceUndoDismissAction.schedule(after: VocabularyAnswerAdvancePolicy.undoDuration) {
            answerAdvanceUndoTarget = nil
        }
    }

}
