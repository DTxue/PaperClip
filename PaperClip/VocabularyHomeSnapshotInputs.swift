import Foundation

struct VocabularyHomeCardCountInput {
    let id: UUID
    let deckID: UUID

    init(id: UUID, deckID: UUID) {
        self.id = id
        self.deckID = deckID
    }

    init(card: VocabularyCard) {
        self.init(id: card.id, deckID: card.deckID)
    }
}
