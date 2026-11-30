import Foundation
import SwiftData

enum VocabularyTestSessionCommitter {
    @MainActor
    static func commit(
        deck: VocabularyDeck,
        batches: [VocabularyTestBatch],
        handwritingTestKind: VocabularyHandwritingTestKind,
        kind: String,
        testSelectionDescription: String?,
        sessionID: UUID = UUID(),
        questionIDByCardID: [UUID: UUID] = [:],
        startedAt: Date,
        activeDuration: TimeInterval? = nil,
        completionEvidence: VocabularyStudySessionCompletionEvidence? = nil,
        modelContext: ModelContext,
        existingSession: VocabularyStudySession? = nil,
        drawingData: (VocabularyTestBatch, Int) -> Data
    ) throws -> Bool {
        let finalAnswers = finalJudgedAnswers(in: batches)
        let questionCount = finalAnswers.count
        guard questionCount > 0 else { return false }
        if let completionEvidence {
            let judgedCardIDs = Set(finalAnswers.map { $0.card.id })
            let frozenCardIDs = Set(completionEvidence.frozenCardIDs)
            guard completionEvidence.testKind == (handwritingTestKind == .spelling ? VocabularyFormalTestKind.spelling.rawValue : VocabularyFormalTestKind.englishDefinition.rawValue),
                  completionEvidence.version == 1,
                  completionEvidence.batchCount == batches.count,
                  completionEvidence.questionFingerprints.count == completionEvidence.frozenCardIDs.count,
                  frozenCardIDs.count == completionEvidence.frozenCardIDs.count,
                  completionEvidence.isComplete == false
                    ? judgedCardIDs.isStrictSubset(of: frozenCardIDs)
                    : judgedCardIDs == frozenCardIDs else { return false }
        }

        let endedAt = Date.now
        let sessionDuration = max(0, activeDuration ?? endedAt.timeIntervalSince(startedAt))
        var sessionItems: [VocabularyStudySessionItem] = []
        sessionItems.reserveCapacity(questionCount)

        let existingItems = existingSession?.items ?? []
        let priorDecisions = Dictionary(existingItems.map { ($0.cardID, $0.isCorrect) }, uniquingKeysWith: { first, _ in first })
        let currentDecisions = Dictionary(uniqueKeysWithValues: finalAnswers.map { ($0.card.id, $0.item.isCorrect) })
        guard priorDecisions.allSatisfy({ currentDecisions[$0.key] == $0.value }) else { return false }

        var recordedEvidence = completionEvidence
        let addedAnswers = finalAnswers.filter { priorDecisions[$0.card.id] == nil }
        if !addedAnswers.isEmpty {
            var stages = existingSession?.completionEvidence?.stages ?? []
            stages.append(VocabularyTestStage(
                completedAt: endedAt,
                totalCount: addedAnswers.count,
                correctCount: addedAnswers.filter { $0.item.isCorrect }.count,
                duration: max(0, sessionDuration - stages.reduce(0) { $0 + $1.duration })
            ))
            recordedEvidence?.stages = stages
        } else {
            recordedEvidence?.stages = existingSession?.completionEvidence?.stages
        }

        let existingItemsByID = Dictionary(existingItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let existingAttemptIDs = existingItems.compactMap(\.handwritingAttemptID)
        let attempts: [VocabularyHandwritingAttempt]
        if existingAttemptIDs.isEmpty {
            attempts = []
        } else {
            attempts = try modelContext.fetch(FetchDescriptor<VocabularyHandwritingAttempt>(
                predicate: #Predicate { existingAttemptIDs.contains($0.id) }
            ))
        }
        let attemptsByID = Dictionary(uniqueKeysWithValues: attempts.map { ($0.id, $0) })

        for answer in finalAnswers {
            let questionID = questionIDByCardID[answer.card.id] ?? UUID()
            let isCorrect = answer.item.isCorrect
            let data = drawingData(answer.batch, answer.localIndex)
            if let attempt = attemptsByID[questionID] {
                if attempt.drawingData != data { attempt.drawingData = data }
                attempt.isCorrect = isCorrect
            } else {
                modelContext.insert(VocabularyHandwritingAttempt(
                    id: questionID,
                    cardID: answer.card.id,
                    deckID: deck.id,
                    drawingData: data,
                    isCorrect: isCorrect
                ))
            }
            sessionItems.append(
                VocabularyStudySessionItemFactory.makeHandwritingTestAnswer(
                    card: answer.card,
                    id: questionID,
                    prompt: handwritingTestKind.prompt(
                        term: answer.card.term,
                        definition: answer.card.definition
                    ),
                    expectedAnswer: handwritingTestKind.referenceAnswer(
                        term: answer.card.term,
                        englishDefinition: answer.card.englishDefinition
                    ),
                    isCorrect: isCorrect,
                    recognizedText: answer.item.recognizedText,
                    comment: answer.item.comment,
                    judgement: formalJudgement(for: answer.item),
                    handwritingAttemptID: questionID
                )
            )
            sessionItems[sessionItems.count - 1].correctionAttemptIDs = existingItemsByID[questionID]?.correctionAttemptIDs
        }

        guard let session = VocabularyStudySessionDraft(
            id: sessionID,
            deckID: deck.id,
            kind: kind,
            startedAt: startedAt,
            endedAt: endedAt,
            items: sessionItems,
            testSelectionDescription: testSelectionDescription,
            duration: sessionDuration,
            completionEvidence: recordedEvidence
        ).makeSession() else { return false }
        if let existingSession {
            existingSession.endedAt = session.endedAt
            existingSession.duration = session.duration
            existingSession.totalCount = session.totalCount
            existingSession.correctCount = session.correctCount
            existingSession.itemsJSON = session.itemsJSON
        } else {
            modelContext.insert(session)
        }
        return true
    }

    private static func formalJudgement(
        for item: VocabularyGradingItem?
    ) -> VocabularyTestJudgement? {
        guard let item else { return nil }
        switch item.comment {
        case "未作答": return .unanswered
        case "未识别到答案": return .recognitionFailed
        case "批改结果缺失", "标准答案缺失": return nil
        default:
            if item.comment.hasPrefix("识别失败：") { return .recognitionFailed }
            return item.isCorrect ? .correct : .incorrect
        }
    }

    private struct FinalJudgedAnswer {
        let questionNumber: Int
        let card: VocabularyCard
        let batch: VocabularyTestBatch
        let localIndex: Int
        let item: VocabularyGradingItem
    }

    private static func finalJudgedAnswers(in batches: [VocabularyTestBatch]) -> [FinalJudgedAnswer] {
        var latestByCardID: [UUID: FinalJudgedAnswer] = [:]
        for batch in batches where batch.result != nil {
            let itemByIndex = VocabularyTestBatchProjection.gradingItemsByIndex(for: batch)
            for localIndex in batch.cards.indices {
                guard let item = itemByIndex[localIndex + 1],
                      let judgement = formalJudgement(for: item),
                      judgement == .correct || (judgement == .incorrect
                          && (!item.recognizedText.isEmpty || item.comment == "人工复核错误"))
                else { continue }
                let answer = FinalJudgedAnswer(
                    questionNumber: batch.questionNumbers.indices.contains(localIndex)
                        ? batch.questionNumbers[localIndex]
                        : batch.startIndex + localIndex + 1,
                    card: batch.cards[localIndex],
                    batch: batch,
                    localIndex: localIndex,
                    item: item
                )
                latestByCardID[answer.card.id] = answer
            }
        }
        return latestByCardID.values.sorted { $0.questionNumber < $1.questionNumber }
    }
}
