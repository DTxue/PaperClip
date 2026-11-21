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
        drawingData: (VocabularyTestBatch, Int) -> Data
    ) throws -> Bool {
        let finalAnswers = finalJudgedAnswers(in: batches)
        let questionCount = finalAnswers.count
        guard questionCount > 0 else { return false }
        if let completionEvidence {
            let judgedCardIDs = Set(finalAnswers.map { $0.card.id })
            guard completionEvidence.testKind == (handwritingTestKind == .spelling ? VocabularyFormalTestKind.spelling.rawValue : VocabularyFormalTestKind.englishDefinition.rawValue),
                  completionEvidence.version == 1,
                  completionEvidence.batchCount == batches.count,
                  completionEvidence.frozenCardIDs.count == questionCount,
                  completionEvidence.questionFingerprints.count == questionCount,
                  Set(completionEvidence.frozenCardIDs).count == questionCount,
                  judgedCardIDs == Set(completionEvidence.frozenCardIDs) else { return false }
        }

        let endedAt = Date.now
        let sessionDuration = max(0, activeDuration ?? endedAt.timeIntervalSince(startedAt))
        var sessionItems: [VocabularyStudySessionItem] = []
        sessionItems.reserveCapacity(questionCount)

        for answer in finalAnswers {
            let questionID = questionIDByCardID[answer.card.id] ?? UUID()
            let isCorrect = answer.item.isCorrect
            modelContext.insert(
                VocabularyHandwritingAttempt(
                    id: questionID,
                    cardID: answer.card.id,
                    deckID: deck.id,
                    drawingData: drawingData(answer.batch, answer.localIndex),
                    isCorrect: isCorrect
                )
            )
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
            completionEvidence: completionEvidence
        ).makeSession() else { return false }
        modelContext.insert(session)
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
        for batch in batches where batch.status == .graded {
            let itemByIndex = VocabularyTestBatchProjection.gradingItemsByIndex(for: batch)
            for localIndex in batch.cards.indices {
                guard let item = itemByIndex[localIndex + 1],
                      let judgement = formalJudgement(for: item),
                      judgement == .correct || judgement == .incorrect else { continue }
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
