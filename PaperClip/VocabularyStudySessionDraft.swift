import Foundation

struct VocabularyStudySessionDraft {
    let id: UUID
    let deckID: UUID
    let kind: String
    let startedAt: Date
    let endedAt: Date
    let duration: TimeInterval
    let items: [VocabularyStudySessionItem]
    let testSelectionDescription: String?
    let completionEvidence: VocabularyStudySessionCompletionEvidence?

    init(
        id: UUID = UUID(),
        deckID: UUID,
        kind: String,
        startedAt: Date,
        endedAt: Date = .now,
        items: [VocabularyStudySessionItem],
        testSelectionDescription: String? = nil,
        duration: TimeInterval? = nil,
        completionEvidence: VocabularyStudySessionCompletionEvidence? = nil
    ) {
        self.id = id
        self.deckID = deckID
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = max(0, duration ?? endedAt.timeIntervalSince(startedAt))
        self.items = items
        self.testSelectionDescription = testSelectionDescription
        self.completionEvidence = completionEvidence
    }

    var isRecordable: Bool {
        !items.isEmpty
    }

    func makeSession() -> VocabularyStudySession? {
        guard isRecordable else { return nil }
        let metrics = VocabularyStudySessionMetrics(correctness: items.map(\.isCorrect))
        return VocabularyStudySession(
            id: id,
            deckID: deckID,
            kind: kind,
            startedAt: startedAt,
            endedAt: endedAt,
            duration: duration,
            totalCount: metrics.totalCount,
            correctCount: metrics.correctCount,
            items: items,
            testSelectionDescription: testSelectionDescription,
            completionEvidence: completionEvidence
        )
    }
}
