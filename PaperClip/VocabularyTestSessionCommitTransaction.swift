import Foundation
import SwiftData

enum VocabularyTestSessionCommitTransaction {
    private enum ReportError: LocalizedError {
        case incompleteRecord

        var errorDescription: String? { "测验记录缺少逐题结果或笔迹数据，无法完成保存。" }
    }

    @MainActor
    @discardableResult
    static func commitAndSave(
        deck: VocabularyDeck,
        batches: [VocabularyTestBatch],
        handwritingTestKind: VocabularyHandwritingTestKind,
        kind: String,
        testSelectionDescription: String?,
        sessionID: UUID,
        questionIDByCardID: [UUID: UUID],
        startedAt: Date,
        activeDuration: TimeInterval,
        completionEvidence: VocabularyStudySessionCompletionEvidence? = nil,
        modelContext: ModelContext,
        drawingData: (VocabularyTestBatch, Int) -> Data
    ) throws -> Bool {
        let existingSession = try modelContext.fetchVocabularyStudySession(id: sessionID)
        let isComplete = completionEvidence?.isComplete != false
        let didCommit = try VocabularyTestSessionCommitBoundary.commit(
            sessionAlreadySaved: {
                guard let existingSession else { return false }
                guard let previous = existingSession.completionEvidence, previous.isComplete == false else { return true }
                return !isComplete && previous.resultVersion >= (completionEvidence?.resultVersion ?? 0)
            },
            persistSessionAndHandwriting: {
                let shouldExport = !modelContext.container.configurations.contains(where: \.isStoredInMemoryOnly)
                var drawingsByCardID: [UUID: Data] = [:]
                let didCommit = try VocabularyTestSessionCommitter.commit(
                    deck: deck,
                    batches: batches,
                    handwritingTestKind: handwritingTestKind,
                    kind: kind,
                    testSelectionDescription: testSelectionDescription,
                    sessionID: sessionID,
                    questionIDByCardID: questionIDByCardID,
                    startedAt: startedAt,
                    activeDuration: activeDuration,
                    completionEvidence: completionEvidence,
                    modelContext: modelContext,
                    existingSession: existingSession
                ) { batch, index in
                    let data = drawingData(batch, index)
                    if shouldExport { drawingsByCardID[batch.cards[index].id] = data }
                    return data
                }
                guard didCommit else { return false }
                guard shouldExport else { return true }
                guard let session = try modelContext.fetchVocabularyStudySession(id: sessionID) else {
                    throw ReportError.incompleteRecord
                }
                let items = session.items
                guard items.count == session.totalCount else { throw ReportError.incompleteRecord }
                let questions = try items.map { item in
                    guard let judgement = item.judgement,
                          let data = drawingsByCardID[item.cardID] else { throw ReportError.incompleteRecord }
                    return VocabularyTestReportRecord.Question(
                        id: item.id,
                        cardID: item.cardID,
                        prompt: item.prompt,
                        expectedAnswer: item.expectedAnswer,
                        recognizedText: item.recognizedText,
                        isCorrect: item.isCorrect,
                        judgement: judgement.rawValue,
                        comment: item.comment,
                        drawingData: data
                    )
                }
                let summary = LearningReportSummary(
                    activityID: session.id,
                    activity: .vocabularyTest,
                    completedAt: session.endedAt,
                    deckName: deck.title,
                    totalCount: session.totalCount,
                    correctCount: session.correctCount,
                    incorrectCount: session.totalCount - session.correctCount,
                    durationSeconds: session.completionEvidence?.durationMeasured == true
                        ? Int(session.duration.rounded()) : nil,
                    testRecord: VocabularyTestReportRecord(
                        deckID: session.deckID,
                        kind: completionEvidence?.testKind ?? session.kind,
                        startedAt: session.startedAt,
                        duration: session.duration,
                        selectionDescription: session.testSelectionDescription,
                        questions: questions,
                        isComplete: isComplete,
                        plannedQuestionCount: completionEvidence?.frozenCardIDs.count,
                        stages: session.completionEvidence?.stages
                    )
                )
                try LearningReportQueue.enqueue(summary, in: modelContext, revisingPublished: existingSession != nil)
                return true
            },
            deleteDraft: { if isComplete { try deleteDraft(sessionID: sessionID, from: modelContext) } },
            save: { try modelContext.saveIfNeeded() },
            rollback: { modelContext.rollback() }
        )
        if didCommit { LearningReportPublisher.publishPending(in: modelContext.container) }
        return didCommit
    }

    @MainActor
    private static func deleteDraft(sessionID: UUID, from modelContext: ModelContext) throws {
        let descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.id == sessionID }
        )
        for draft in try modelContext.fetch(descriptor) {
            modelContext.delete(draft)
        }
    }
}
