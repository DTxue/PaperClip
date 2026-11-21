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
        modelContext: ModelContext,
        drawingData: (VocabularyTestBatch, Int) -> Data
    ) throws -> Bool {
        if try modelContext.fetchVocabularyStudySession(id: sessionID) != nil {
            try deleteDraft(sessionID: sessionID, from: modelContext)
            try modelContext.saveOrRollbackIfNeeded()
            return true
        }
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
            modelContext: modelContext,
            drawingData: drawingData
        )
        guard didCommit else { return false }
        try deleteDraft(sessionID: sessionID, from: modelContext)
        try modelContext.saveOrRollbackIfNeeded()
        return true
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
