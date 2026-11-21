import Foundation
import SwiftData

enum VocabularyTestSessionCommitTransaction {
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
        try VocabularyTestSessionCommitBoundary.commit(
            sessionAlreadySaved: {
                try modelContext.fetchVocabularyStudySession(id: sessionID) != nil
            },
            persistSessionAndHandwriting: {
                try VocabularyTestSessionCommitter.commit(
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
                    drawingData: drawingData
                )
            },
            deleteDraft: { try deleteDraft(sessionID: sessionID, from: modelContext) },
            save: { try modelContext.saveIfNeeded() },
            rollback: { modelContext.rollback() }
        )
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
