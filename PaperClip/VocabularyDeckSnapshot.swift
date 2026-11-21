import Foundation

struct VocabularyDeckSnapshot {
    let visibleCards: [VocabularyCardRowData]

    init(cards: [VocabularyCardRowData], searchText: String) {
        visibleCards = cards.filter { $0.matchesSearch(searchText) }
    }
}
