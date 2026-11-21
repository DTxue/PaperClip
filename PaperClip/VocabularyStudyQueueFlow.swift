import Foundation

extension VocabularyStudyView {
    func startSession() {
        fetchSessionData()
        queue = buildQueue()
        index = 0
        sessionStartedAt = .now
        sessionItems = []
        didRecordSession = false
        prepareQuestion()
    }

    func fetchSessionData() {
        let deckID = deck.id

        do {
            allCards = try modelContext.fetchVocabularySessionCards(deckID: deckID)
            masteryRecords = try modelContext.fetchVocabularyTestMasteryRecords(deckID: deckID)
        } catch {
            allCards = []
            masteryRecords = []
            alert = AppAlert(title: "无法读取学习队列", error: error)
        }
    }

    func buildQueue() -> [VocabularyCard] {
        VocabularyStudyQueueBuilder.buildQueue(
            cards: allCards,
            records: masteryRecords,
            maximumQueueCount: maximumQueueCount
        )
    }
}
