import Foundation

import SwiftData

enum VocabularyTestDraftPersistence {
    enum PersistenceError: Error {
        case missingSessionSnapshot
        case identifierBelongsToDifferentSession
    }

    @MainActor
    static func save(_ payload: VocabularyTestDraftSavePayload, modelContext: ModelContext) throws {
        guard let session = payload.sessionSnapshot else {
            throw PersistenceError.missingSessionSnapshot
        }

        let sessionID = session.sessionID
        let idDescriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.id == sessionID }
        )
        if let existing = try modelContext.fetch(idDescriptor).first {
            guard existing.deckID == session.deckID,
                  existing.mode == session.testKind.rawValue else {
                throw PersistenceError.identifierBelongsToDifferentSession
            }
            existing.batchSize = payload.batchSize
            existing.currentBatchIndex = payload.currentBatchIndex
            existing.currentQuestionIndex = payload.currentQuestionIndex
            existing.currentDrawingData = payload.currentDrawingData
            existing.didFinishAnswering = payload.didFinishAnswering
            existing.startedAt = payload.startedAt
            existing.updatedAt = .now
            existing.batchesJSON = VocabularyTestSessionDraftCodec.encode(
                session: session,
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
    }

    @MainActor
    static func discard(sessionID: UUID, modelContext: ModelContext) throws {
        let descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.id == sessionID }
        )
        for draft in try modelContext.fetch(descriptor) {
            modelContext.delete(draft)
        }
        try modelContext.saveOrRollbackIfNeeded()
    }

    @MainActor
    static func quarantineCorruptedDraft(id: UUID, modelContext: ModelContext) throws {
        let descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.id == id }
        )
        for draft in try modelContext.fetch(descriptor) {
            draft.mode = "\(draft.mode).corrupted.\(UUID().uuidString.prefix(8))"
            draft.updatedAt = .now
        }
        try modelContext.saveOrRollbackIfNeeded()
    }
}
