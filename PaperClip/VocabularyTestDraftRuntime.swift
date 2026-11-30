import Foundation
import PencilKit
import SwiftData

struct VocabularyDraftDrawingKey: Hashable {
    let batchID: Int
    let drawingIndex: Int
}

struct VocabularyTestGradingTaskContext {
    let sessionID: UUID
    let taskID: UUID
}

final class VocabularyTestGradingTaskStore {
    private var sessionID = UUID()
    private var tasksByBatchID: [Int: Task<Void, Never>] = [:]
    private var taskIDsByBatchID: [Int: UUID] = [:]

    func prepareTask(batchID: Int) -> VocabularyTestGradingTaskContext {
        tasksByBatchID[batchID]?.cancel()
        let taskID = UUID()
        taskIDsByBatchID[batchID] = taskID
        return VocabularyTestGradingTaskContext(sessionID: sessionID, taskID: taskID)
    }

    func setTask(_ task: Task<Void, Never>, batchID: Int, taskID: UUID) {
        guard taskIDsByBatchID[batchID] == taskID else {
            task.cancel()
            return
        }
        tasksByBatchID[batchID] = task
    }

    func restart() {
        cancelAll()
        sessionID = UUID()
    }

    func cancelAll() {
        for task in tasksByBatchID.values {
            task.cancel()
        }
        tasksByBatchID.removeAll()
        taskIDsByBatchID.removeAll()
    }

    func isCurrent(sessionID: UUID, taskID: UUID, batchID: Int) -> Bool {
        self.sessionID == sessionID && taskIDsByBatchID[batchID] == taskID
    }

    func clear(batchID: Int, taskID: UUID) {
        guard taskIDsByBatchID[batchID] == taskID else { return }
        tasksByBatchID[batchID] = nil
        taskIDsByBatchID[batchID] = nil
    }
}

final class VocabularyDraftDrawingDataCache {
    private var dataByDrawingKey: [VocabularyDraftDrawingKey: Data] = [:]

    func set(_ data: Data, for key: VocabularyDraftDrawingKey) {
        dataByDrawingKey[key] = data
    }

    func data(for key: VocabularyDraftDrawingKey, drawing: PKDrawing) -> Data {
        if let cached = dataByDrawingKey[key] {
            return cached
        }
        let data = DrawingDataSupport.data(from: drawing)
        dataByDrawingKey[key] = data
        return data
    }

    func removeValue(for key: VocabularyDraftDrawingKey) {
        dataByDrawingKey[key] = nil
    }

    func removeAll() {
        dataByDrawingKey.removeAll(keepingCapacity: true)
    }
}

extension VocabularyTestView {
    @MainActor
    @discardableResult
    func saveTestDraft() -> Bool {
        guard let session = sessionSnapshot, !didRecordSession else { return false }
        if var updated = sessionSnapshot {
            if let batch = activeBatch,
               batch.status == .answering,
               let card = currentCard {
                updated.currentBatchID = batch.id
                updated.currentQuestionID = updated.questions.first(where: { $0.cardID == card.id })?.id
                updated.selectedBatchPercent = selectedBatchPercent ?? updated.selectedBatchPercent
            }
            updated.activeDuration = activeDurationTracker.duration
            updated.lastActivityCheckpointAt = .now
            let canvasSize = answerCanvasSession.canvasSize
            if canvasSize.width > 0 && canvasSize.height > 0 {
                updated.currentCanvasLayout = VocabularyTestCanvasLayout(
                    width: Double(canvasSize.width),
                    height: Double(canvasSize.height)
                )
            }
            sessionSnapshot = updated
        }

        let drawing = answerCanvasSession.snapshot(fallback: currentDrawing, reloadToken: currentDrawingReloadToken)
        currentDrawing = drawing
        let batchSnapshots = batches.map { batch in
            VocabularyTestDraftBatchSnapshot(
                id: batch.id,
                startIndex: batch.startIndex,
                cardIDs: batch.cards.map(\.id),
                drawingsData: batch.drawings.indices.map { encodedDrawingData(for: batch, drawingIndex: $0) },
                status: batch.status.rawValue,
                gradingAttempts: batch.submissionVersion,
                drawingLayouts: batch.drawingLayouts,
                drawingQuestionIDs: batch.answeredQuestionIDs,
                result: batch.result,
                errorMessage: batch.errorMessage
            )
        }
        let payload = VocabularyTestDraftSavePayload(
            batchSize: selectedBatchPercent?.rawValue ?? 0,
            currentBatchIndex: currentBatchIndex,
            currentQuestionIndex: currentIndex,
            currentDrawingData: DrawingDataSupport.data(from: drawing),
            didFinishAnswering: isCheckingBatch || activeBatch?.status == .grading,
            startedAt: session.startedAt,
            batches: batchSnapshots,
            sessionSnapshot: sessionSnapshot
        )

        do {
            try VocabularyTestDraftPersistence.save(payload, modelContext: modelContext)
            return true
        } catch {
            alert = AppAlert(title: "无法保存默写进度", error: error)
            return false
        }
    }

    func saveProgressAndExit() {
        VocabularyTestExitSaveFlow.saveThenExit(save: { saveTestDraft() && finishSessionIfReady() }) {
            activeDurationTracker.pause()
            dismiss()
        }
    }

    @MainActor
    func discardCurrentTestAndExit() {
        dismissAnswerAdvanceUndo()
        drawingAutoSaveAction.cancel()
        cancelGradingTasks()
        activeDurationTracker.pause()
        isConfirmingEmptyAnswer = false
        isConfirmingTestExit = false
        isConfirmingDiscardTest = false

        if let sessionID = sessionSnapshot?.sessionID {
            if !didRecordSession, !completedQuestionIDs(in: batches).isEmpty {
                guard saveTestDraft(), finishSessionIfReady() else { return }
            }
            do {
                try VocabularyTestDraftPersistence.discard(sessionID: sessionID, modelContext: modelContext)
            } catch {
                alert = AppAlert(title: "无法放弃本场测验", error: error)
                return
            }
        }
        startNewTestSession()
        dismiss()
    }

    @MainActor
    func quarantineCorruptedDraft() {
        guard let draftID = corruptedDraftID else { return }
        do {
            try VocabularyTestDraftPersistence.quarantineCorruptedDraft(id: draftID, modelContext: modelContext)
            corruptedDraftID = nil
            startNewTestSession()
        } catch {
            alert = AppAlert(title: "无法隔离损坏草稿", error: error)
        }
    }

    @MainActor
    func restoreTestDraft() {
        do {
            guard let draft = try fetchTestDraft(deckID: deck.id, testKind: handwritingTestKind) else { return }
            guard let session = draft.sessionSnapshot,
                  session.deckID == deck.id,
                  session.testKind == handwritingTestKind,
                  session.version == VocabularyTestSessionSnapshot.currentVersion else {
                corruptedDraftID = draft.id
                return
            }
            if let recorded = try modelContext.fetchVocabularyStudySession(id: session.sessionID),
               recorded.completionEvidence?.isComplete != false {
                try VocabularyTestDraftPersistence.discard(sessionID: session.sessionID, modelContext: modelContext)
                return
            }
            guard let activeDrawing = try? PKDrawing(data: draft.currentDrawingData) else {
                corruptedDraftID = draft.id
                return
            }
            let questionByCardID = Dictionary(uniqueKeysWithValues: session.questions.map { ($0.cardID, $0) })
            batches = draft.batches.compactMap { savedBatch in
                let questions = savedBatch.cardIDs.compactMap { questionByCardID[$0] }
                guard questions.count == savedBatch.cardIDs.count else { return nil }
                let restoredDrawings = savedBatch.drawingsData.compactMap { try? PKDrawing(data: $0) }
                let restoredQuestionIDs = savedBatch.drawingQuestionIDs
                    ?? Array(questions.prefix(restoredDrawings.count).map(\.id))
                let expectedQuestionIDs = Array(questions.prefix(restoredDrawings.count).map(\.id))
                var restoredLayouts = savedBatch.drawingLayouts ?? []
                guard restoredDrawings.count == savedBatch.drawingsData.count,
                      restoredQuestionIDs.count == restoredDrawings.count,
                      restoredQuestionIDs == expectedQuestionIDs,
                      restoredLayouts.count <= restoredDrawings.count else { return nil }
                let fallbackLayout = session.currentCanvasLayout ?? VocabularyTestCanvasLayout(width: 0, height: 0)
                while restoredLayouts.count < restoredDrawings.count {
                    restoredLayouts.append(fallbackLayout)
                }
                let restoredStatus = VocabularyTestBatchStatus(rawValue: savedBatch.status) ?? .answering
                let restoredBatch = VocabularyTestBatch(
                    id: savedBatch.id,
                    startIndex: savedBatch.startIndex,
                    cards: questions.map { question in
                        VocabularyCard(
                            id: question.cardID,
                            deckID: session.deckID,
                            term: question.term,
                            definition: question.definition,
                            englishDefinition: question.englishDefinition,
                            alternativeAnswersText: question.alternativeAnswersText
                        )
                    },
                    questionNumbers: questions.map(\.questionNumber),
                    answeredQuestionIDs: restoredQuestionIDs,
                    drawingLayouts: restoredLayouts,
                    drawings: restoredDrawings,
                    submissionVersion: savedBatch.gradingAttempts,
                    status: restoredStatus == .grading ? .failed : restoredStatus,
                    result: savedBatch.result,
                    errorMessage: restoredStatus == .grading
                        ? "批阅中断，请重试。"
                        : savedBatch.errorMessage
                )
                return restoredBatch
            }
            guard batches.count == draft.batches.count else {
                corruptedDraftID = draft.id
                batches = []
                return
            }
            corruptedDraftID = nil
            sessionSnapshot = session
            activeDurationTracker.restore(accumulatedDuration: session.activeDuration)
            selectedBatchPercent = session.selectedBatchPercent
            startedAt = session.startedAt
            didRecordSession = false
            currentBatchIndex = min(max(0, draft.currentBatchIndex), max(0, batches.count - 1))
            currentIndex = max(0, draft.currentQuestionIndex)
            isCheckingBatch = draft.didFinishAnswering && batches.indices.contains(currentBatchIndex)
                && batches[currentBatchIndex].status == .answering
            if batches.indices.contains(currentBatchIndex) {
                currentIndex = min(currentIndex, max(0, batches[currentBatchIndex].cards.count - 1))
                if batches[currentBatchIndex].status == .answering {
                    activeDurationTracker.resume()
                }
            }
            replaceCurrentDrawing(with: activeDrawing, layout: session.currentCanvasLayout)
            let complete = completedQuestionIDs(in: batches).count >= session.questions.count
            if complete {
                isPreparingNextBatch = false
                isCheckingBatch = false
                activeDurationTracker.pause()
                if !batches.indices.contains(currentBatchIndex) || batches[currentBatchIndex].status != .graded,
                   let lastGradedIndex = batches.lastIndex(where: { $0.status == .graded }) {
                    currentBatchIndex = lastGradedIndex
                }
            } else {
                isPreparingNextBatch = batches.last?.status == .graded
            }
            finishSessionIfReady()
        } catch {
            alert = AppAlert(title: "无法恢复默写进度", error: error)
        }
    }

    @MainActor
    func deleteTestDraft(sessionID: UUID) throws {
        let descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.id == sessionID }
        )
        for draft in try modelContext.fetch(descriptor) {
            modelContext.delete(draft)
        }
    }

    @MainActor
    private func fetchTestDraft(
        deckID: UUID,
        testKind: VocabularyHandwritingTestKind
    ) throws -> VocabularyTestDraft? {
        let mode = testKind.rawValue
        var descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.deckID == deckID && $0.mode == mode },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

}
