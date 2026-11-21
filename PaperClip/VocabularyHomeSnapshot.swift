import Foundation

struct VocabularyHomeSnapshot {
    let totalCardCount: Int
    let masteryCandidateCount: Int
    let cardCountByDeckID: [UUID: Int]

    static let empty = VocabularyHomeSnapshot(deckIDs: [], cards: [], records: [])

    init(
        deckIDs: [UUID],
        cards: [VocabularyHomeCardCountInput],
        records: [VocabularyTestJudgementRecord]
    ) {
        let visibleDecks = Set(deckIDs)
        var validCards: [UUID: Set<UUID>] = Dictionary(uniqueKeysWithValues: deckIDs.map { ($0, []) })
        for card in cards where visibleDecks.contains(card.deckID) {
            validCards[card.deckID, default: []].insert(card.id)
        }
        cardCountByDeckID = validCards.mapValues(\.count)
        totalCardCount = validCards.values.reduce(0) { $0 + $1.count }

        let mastery = VocabularyTestMasteryCalculator.calculate(records: records)
        masteryCandidateCount = validCards.values.flatMap { $0 }.filter { cardID in
            mastery[VocabularyTestMasteryKey(cardID: cardID, testKind: .spelling)]?.status != .mastered
        }.count
    }

    init(deckIDs: [UUID], fetchedCards: [VocabularyCard], records: [VocabularyTestJudgementRecord]) {
        self.init(
            deckIDs: deckIDs,
            cards: fetchedCards.map(VocabularyHomeCardCountInput.init),
            records: records
        )
    }
}
