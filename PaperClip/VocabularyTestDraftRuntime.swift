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
    func saveTestDraft() {
        guard let session = sessionSnapshot, !didRecordSession else { return }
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

        let drawing = answerCanvasSession.snapshot(fallback: currentDrawing)
        currentDrawing = drawing
        let batchSnapshots = batches.map { batch in
            VocabularyTestDraftBatchSnapshot(
                id: batch.id,
                startIndex: batch.startIndex,
                cardIDs: batch.cards.map(\.id),
                drawingsData: batch.drawings.map(DrawingDataSupport.data(from:)),
                status: batch.status.rawValue,
                gradingAttempts: 0,
                drawingLayouts: batch.drawingLayouts,
                result: batch.result,
                errorMessage: batch.errorMessage
            )
        }
        let payload = VocabularyTestDraftSavePayload(
            batchSize: selectedBatchPercent?.rawValue ?? 0,
            currentBatchIndex: currentBatchIndex,
            currentQuestionIndex: currentIndex,
            currentDrawingData: DrawingDataSupport.data(from: drawing),
            didFinishAnswering: activeBatch?.status == .grading,
            startedAt: session.startedAt,
            batches: batchSnapshots,
            sessionSnapshot: sessionSnapshot
        )

        do {
            if let existing = try fetchTestDraft(deckID: session.deckID, testKind: session.testKind) {
                existing.id = session.sessionID
                existing.mode = session.testKind.rawValue
                existing.batchSize = payload.batchSize
                existing.currentBatchIndex = payload.currentBatchIndex
                existing.currentQuestionIndex = payload.currentQuestionIndex
                existing.currentDrawingData = payload.currentDrawingData
                existing.didFinishAnswering = payload.didFinishAnswering
                existing.startedAt = payload.startedAt
                existing.updatedAt = .now
                existing.batchesJSON = VocabularyTestSessionDraftCodec.encode(
                    session: sessionSnapshot ?? session,
                    batches: payload.batches
                )
            } else {
                modelContext.insert(
                    VocabularyTestDraft(
                        id: session.sessionID,
                        deckID: session.deckID,
                        mode: session.testKind.rawValue,
                        payload: payload
                    )
                )
            }
            try modelContext.saveOrRollbackIfNeeded()
        } catch {
            alert = AppAlert(title: "无法保存默写进度", error: error)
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
                alert = AppAlert(
                    title: "无法恢复旧版默写草稿",
                    message: "原草稿仍保留在本机。请先保存整库备份，再联系支持处理。"
                )
                return
            }
            guard let activeDrawing = try? PKDrawing(data: draft.currentDrawingData) else {
                alert = AppAlert(title: "无法读取当前笔迹", message: "原草稿仍保留，请勿覆盖或删除。")
                return
            }
            let questionByCardID = Dictionary(uniqueKeysWithValues: session.questions.map { ($0.cardID, $0) })
            batches = draft.batches.compactMap { savedBatch in
                let questions = savedBatch.cardIDs.compactMap { questionByCardID[$0] }
                guard questions.count == savedBatch.cardIDs.count else { return nil }
                let restoredDrawings = savedBatch.drawingsData.compactMap { try? PKDrawing(data: $0) }
                var restoredLayouts = savedBatch.drawingLayouts ?? []
                guard restoredDrawings.count == savedBatch.drawingsData.count,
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
                    drawingLayouts: restoredLayouts,
                    drawings: restoredDrawings,
                    status: restoredStatus == .grading ? .failed : restoredStatus,
                    result: savedBatch.result,
                    errorMessage: restoredStatus == .grading
                        ? "批阅中断，请重试。"
                        : savedBatch.errorMessage
                )
                return restoredBatch
            }
            guard batches.count == draft.batches.count else {
                alert = AppAlert(title: "无法恢复默写", message: "保存的题目快照不完整，原草稿仍保留。")
                batches = []
                return
            }
            sessionSnapshot = session
            activeDurationTracker.restore(accumulatedDuration: session.activeDuration)
            selectedBatchPercent = session.selectedBatchPercent
            startedAt = session.startedAt
            sessionMode = .regular
            didRecordSession = false
            currentBatchIndex = min(max(0, draft.currentBatchIndex), max(0, batches.count - 1))
            currentIndex = max(0, draft.currentQuestionIndex)
            if batches.indices.contains(currentBatchIndex) {
                currentIndex = min(currentIndex, max(0, batches[currentBatchIndex].cards.count - 1))
                questionCount = batches[currentBatchIndex].cards.count
                if batches[currentBatchIndex].status == .answering {
                    activeDurationTracker.resume()
                }
            }
            replaceCurrentDrawing(with: activeDrawing)
            let complete = completedQuestionIDs(in: batches).count >= session.questions.count
            isPreparingNextBatch = !complete && batches.last?.status == .graded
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
