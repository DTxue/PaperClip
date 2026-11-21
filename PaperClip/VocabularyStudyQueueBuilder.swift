import Foundation

enum VocabularyStudyQueueBuilder {
    static func buildQueue(
        cards: [VocabularyCard],
        records: [VocabularyTestJudgementRecord],
        maximumQueueCount: Int
    ) -> [VocabularyCard] {
        VocabularyStudyQueuePlan(
            cards: cards,
            records: records,
            maximumQueueCount: maximumQueueCount
        ).makeQueue()
    }
}
