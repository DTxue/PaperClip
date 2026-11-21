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
                    .contains(item.comment)
                guard item.isCorrect || (!unresolvedComment && !item.recognizedText.isEmpty) else { continue }
                latestByCardID[question.card.id] = question
            }
        }
        return latestByCardID.values.sorted { $0.globalIndex < $1.globalIndex }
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
            currentAnswerHasInk: DrawingDataSupport.hasInk(currentAnswer),
            storedDrawingCount: batches[target.batchIndex].drawings.count
        ) else {
            return
        }

        let restoredDrawing = batches[target.batchIndex].drawings.removeLast()
        let cacheKey = VocabularyDraftDrawingKey(
            batchID: batches[target.batchIndex].id,
            drawingIndex: target.drawingIndex
        )
        draftDrawingDataCache.removeValue(for: cacheKey)
        dismissAnswerAdvanceUndo()
        currentIndex = target.answeredQuestionIndex
        replaceCurrentDrawing(with: restoredDrawing)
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
