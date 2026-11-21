extension VocabularyTestView {
    func finishSessionIfReady() {
        guard !didRecordSession else { return }
        guard let batch = activeBatch, batch.status == .graded,
              let session = sessionSnapshot else { return }
        guard completedQuestionIDs(in: batches).count == session.questions.count else {
            saveTestDraft()
            return
        }
        commitToScheduler(kind: handwritingTestKind.sessionKind)
    }

    func commitToScheduler(kind: String) {
        guard !didRecordSession else { return }
        guard let session = sessionSnapshot else { return }
        do {
            activeDurationTracker.pause()
            let didCommit = try VocabularyTestSessionCommitTransaction.commitAndSave(
                deck: deck,
                batches: batches,
                handwritingTestKind: handwritingTestKind,
                kind: kind,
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
                    resultVersion: max(1, session.resultVersion)
                ),
                modelContext: modelContext
            ) { batch, drawingIndex in
                encodedDrawingData(for: batch, drawingIndex: drawingIndex)
            }
            guard didCommit else {
                activeDurationTracker.resume()
                return
            }
            didRecordSession = true
            isPreparingNextBatch = false
        } catch {
            activeDurationTracker.resume()
            alert = AppAlert(title: "无法记录测验结果", error: error)
        }
    }
}
