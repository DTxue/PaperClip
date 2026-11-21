import Foundation

struct VocabularyMasteryRowData: Identifiable {
    let card: VocabularyCard
    let spelling: VocabularyTestMastery
    let englishDefinition: VocabularyTestMastery

    var id: UUID { card.id }
}

enum VocabularyMasteryRowBuilder {
    static func rows(
        cards: [VocabularyCard],
        records: [VocabularyTestJudgementRecord]
    ) -> [VocabularyMasteryRowData] {
        let masteryByKey = VocabularyTestMasteryCalculator.calculate(records: records)
        return cards.map { card in
            VocabularyMasteryRowData(
                card: card,
                spelling: masteryByKey[VocabularyTestMasteryKey(cardID: card.id, testKind: .spelling)] ?? .unmeasured,
                englishDefinition: masteryByKey[VocabularyTestMasteryKey(cardID: card.id, testKind: .englishDefinition)] ?? .unmeasured
            )
        }.sorted { lhs, rhs in
            let leftRank = statusRank(lhs.spelling.status)
            let rightRank = statusRank(rhs.spelling.status)
            return leftRank == rightRank
                ? lhs.card.createdAt < rhs.card.createdAt
                : leftRank < rightRank
        }
    }

    static func statusCount(
        _ status: VocabularyTestMasteryStatus,
        for rows: [VocabularyMasteryRowData]
    ) -> Int {
        rows.filter { $0.spelling.status == status }.count
    }

    private static func statusRank(_ status: VocabularyTestMasteryStatus) -> Int {
        switch status {
        case .reinforce: 0
        case .unmeasured: 1
        case .mastered: 2
        }
    }
}
