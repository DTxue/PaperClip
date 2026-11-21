import Foundation

extension VocabularyDeckView {
    func refreshDeckSnapshot() {
        let deckID = deck.id
        do {
            allCards = try modelContext.fetchVocabularyCards(
                deckID: deckID,
                propertiesToFetch: VocabularyCardRowData.propertiesToFetch
            ).map(VocabularyCardRowData.init)
        } catch {
            allCards = []
            alert = AppAlert(title: "无法读取\(deck.kind.collectionName)内容", error: error)
        }
    }

    func deleteCard(_ card: VocabularyCardRowData) {
        let cardID = card.id
        do {
            try modelContext.deleteVocabularyCardCascade(cardID: cardID)
            deck.updatedAt = .now
            try modelContext.saveOrRollbackIfNeeded()
            refreshDeckSnapshot()
        } catch {
            alert = AppAlert(title: "无法删除\(deck.kind.itemName)", error: error)
        }
    }

}
