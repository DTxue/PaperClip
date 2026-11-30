extension VocabularyTestView {
    @discardableResult
    func finishSessionIfReady() -> Bool {
        guard !didRecordSession, let session = sessionSnapshot else { return false }
        let completedCount = completedQuestionIDs(in: batches).count
        guard completedCount > 0 else { return true }
        return saveTestResults(isComplete: completedCount == session.questions.count)
    }

    private func saveTestResults(isComplete: Bool) -> Bool {
        guard !didRecordSession, let session = sessionSnapshot else { return false }
        do {
            if isComplete { activeDurationTracker.pause() }
            let didCommit = try VocabularyTestSessionCommitTransaction.commitAndSave(
                deck: deck,
                batches: batches,
                handwritingTestKind: handwritingTestKind,
                kind: handwritingTestKind.sessionKind,
                testSelectionDescription: nil,
                sessionID: session.sessionID,
                questionIDByCardID: Dictionary(uniqueKeysWithValues: session.questions.map { ($0.cardID, $0.id) }),
                startedAt: startedAt,
                activeDuration: activeDurationTracker.duration,
                completionEvidence: VocabularyStudySessionCompletionEvidence(
                    testKind: (handwritingTestKind == .spelling ? VocabularyFormalTestKind.spelling : .englishDefinition).rawValue,
                    frozenCardIDs: session.questions.map(\.cardID),
                    questionFingerprints: session.questions.map { question in
                        [
                            handwritingTestKind.rawValue,
                            session.matchPolicy.rawValue,
                            handwritingTestKind.prompt(term: question.term, definition: question.definition),
                            handwritingTestKind.referenceAnswer(term: question.term, englishDefinition: question.englishDefinition),
                            question.alternativeAnswersText
                        ].joined(separator: "\u{0}")
                    },
                    batchCount: batches.count,
                    resultVersion: max(1, session.resultVersion),
                    isComplete: isComplete
                ),
                modelContext: modelContext
            ) { batch, drawingIndex in
                encodedDrawingData(for: batch, drawingIndex: drawingIndex)
            }
            if didCommit && isComplete {
                didRecordSession = true
                isPreparingNextBatch = false
            }
            return didCommit
        } catch {
            alert = AppAlert(title: "无法记录测验结果", error: error)
            return false
        }
    }
}
