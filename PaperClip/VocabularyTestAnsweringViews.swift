import SwiftUI
import PencilKit

extension VocabularyTestView {
    @ViewBuilder
    func regularSessionView(_ snapshot: VocabularyTestViewSnapshot) -> some View {
        if let batch = activeBatch {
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
                            commitToScheduler(kind: handwritingTestKind.sessionKind)
                        } else {
                            selectedBatchPercent = nil
                            isPreparingNextBatch = true
                        }
                    },
                    onRetryRecognition: { startBatchGrading(batchIndex: currentBatchIndex) },
                    onManualReview: { cardID, isCorrect in
                        recordManualReview(cardID: cardID, isCorrect: isCorrect)
                    },
                    continueTitle: didRecordSession ? "开始新测验"
                        : sessionIsComplete ? "重试保存" : "继续下一批"
                )
            case .failed:
                VocabularyTestErrorView(message: batch.errorMessage ?? "请稍后重试。") {
                    startBatchGrading(batchIndex: currentBatchIndex)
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

    func recordManualReview(cardID: UUID, isCorrect: Bool) {
        guard batches.indices.contains(currentBatchIndex),
              batches[currentBatchIndex].status == .graded,
              let localIndex = batches[currentBatchIndex].cards.firstIndex(where: { $0.id == cardID }),
              let result = batches[currentBatchIndex].result else { return }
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
        batches[currentBatchIndex].result = VocabularyGradingResult(items: revisedItems)
        if var session = sessionSnapshot {
            session.resultVersion += 1
            sessionSnapshot = session
        }
        saveTestDraft()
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
        let drawing = answerCanvasSession.snapshot(fallback: currentDrawing)
        currentDrawing = drawing
        guard !VocabularyAnswerAdvancePolicy.requiresConfirmation(
            hasInk: DrawingDataSupport.hasInk(drawing)
        ) else {
            isConfirmingEmptyAnswer = true
            return
        }
        advanceQuestion()
    }

    func undoLastAnswerAdvance() {
        guard let target = answerAdvanceUndoTarget,
              batches.indices.contains(target.batchIndex),
              batches[target.batchIndex].status == .answering else {
            dismissAnswerAdvanceUndo()
            return
        }

        let currentAnswer = answerCanvasSession.snapshot(fallback: currentDrawing)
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
        replaceCurrentDrawing(with: restored.drawing)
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
