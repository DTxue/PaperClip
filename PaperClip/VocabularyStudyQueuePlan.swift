import Foundation

struct VocabularyStudyQueuePlan {
    let queueLimit: Int
    let cards: [VocabularyCard]
    let records: [VocabularyTestJudgementRecord]

    init(cards: [VocabularyCard], records: [VocabularyTestJudgementRecord], maximumQueueCount: Int) {
        self.cards = cards
        self.records = records
        queueLimit = max(0, maximumQueueCount)
    }

    func makeQueue() -> [VocabularyCard] {
        guard queueLimit > 0 else { return [] }
        let mastery = VocabularyTestMasteryCalculator.calculate(records: records)
        let reinforce = cards.filter {
            mastery[VocabularyTestMasteryKey(cardID: $0.id, testKind: .spelling)]?.status == .reinforce
        }
        let unmeasured = cards.filter {
            mastery[VocabularyTestMasteryKey(cardID: $0.id, testKind: .spelling)] == nil
        }
        return Array((reinforce + unmeasured).prefix(queueLimit))
    }
}

enum VocabularyFlashcardQueue {
    static func orderedCards(cards: [VocabularyCard]) -> [VocabularyCard] {
        cards
    }
}
